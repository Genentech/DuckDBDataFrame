### - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
### Errors at the boundaries of DuckDB
###
### A query that fails in DuckDB comes back as a stack of messages from dbplyr,
### duckdb and rlang that holds the SQL, which can be a screen long and has the
### cause on one line of it. The helpers here turn that into one classed
### condition whose message is the cause, and keep the original in 'parent'.
###

.SECRET_QUERY_KEYS <- paste0(
    "X-Amz-Signature|X-Amz-Credential|X-Amz-Security-Token|X-Goog-Signature|",
    "X-Goog-Credential|AWSAccessKeyId|Signature|sig|sv|se|sp|token|access_token|",
    "sas_token|api_key|apikey|key|client_secret|refresh_token|id_token|auth_token|",
    "password|passwd|secret|sas|authorization|credential")

#' @export
#' @rdname parquet-io
#' @examples
#' redactSecrets("could not read https://user:pw@host/p?X-Amz-Signature=abc&a=1")
redactSecrets <- function(text) {
    ok <- !is.na(text)
    if (any(ok)) {
        urls <- text[ok]
        found <- gregexpr("[A-Za-z][A-Za-z0-9+.-]*://[^[:space:]'\"]+", urls, perl = TRUE)
        regmatches(urls, found) <- lapply(regmatches(urls, found), function(u) {
            vapply(u, .redactUrl, "", USE.NAMES = FALSE)
        })
        text[ok] <- urls
    }
    text <- gsub("(://)[^/@[:space:]'\"]+@", "\\1***@", text, perl = TRUE)
    # the "?" can be "[?]" in a path that was escaped for a glob
    text <- gsub(sprintf("((?:[?&]|\\[\\?\\])(?:%s)=)[^&[:space:]'\"]*", .SECRET_QUERY_KEYS),
                 "\\1***", text, perl = TRUE, ignore.case = TRUE)
    text
}

.redactUrl <- function(u) {
    u <- sub("^([A-Za-z][A-Za-z0-9+.-]*://)[^/@[:space:]'\"]+:(?!\\d+(?:/|$))[^@[:space:]'\"]*@",
             "\\1***@", u, perl = TRUE)
    u <- sub("^([A-Za-z][A-Za-z0-9+.-]*://)[^/@[:space:]'\"]+@", "\\1***@", u, perl = TRUE)
    gsub("((?:[?&#]|\\[\\?\\])[^=&#[:space:]'\"]+=)[^&#[:space:]'\"]*", "\\1***", u, perl = TRUE)
}

.redactCondition <- function(e) {
    for (field in c("message", "body", "header", "raw_message")) {
        if (is.character(e[[field]])) {
            e[[field]] <- redactSecrets(e[[field]])
        }
    }
    if (inherits(e[["parent"]], "condition")) {
        e[["parent"]] <- .redactCondition(e[["parent"]])
    }
    e
}

.packageCondition <- function(kind, classes, message, ...) {
    structure(class = c(classes, kind, "condition"),
              list(message = message, call = NULL, ...))
}

.stopClassed <- function(classes, message, ...) {
    stop(.packageCondition("error", unique(c(classes, "duckdbdataframe_error")), message, ...))
}

.warnClassed <- function(classes, message, ...) {
    warning(.packageCondition("warning", classes, message, ...))
}

.duckdbErrorSummary <- function(e) {
    lines <- strsplit(redactSecrets(conditionMessage(e)), "\n", fixed = TRUE)[[1L]]
    lines <- lines[nzchar(trimws(lines))]
    cause <- grep("^! ", lines, value = TRUE)
    short <- if (length(cause)) sub("^! ", "", cause[length(cause)]) else lines[1L]
    type <- sub("^.*Error type: ([A-Z_]+).*$", "\\1",
                grep("Error type: ", lines, value = TRUE)[1L])
    list(message = short, type = if (is.na(type) || !nzchar(type)) NULL else tolower(type))
}

.isSuiteCondition <- function(e) {
    any(grepl("^(duckdbdataframe|duckdbarray|duckdbspatial|duckdbgranges|biocduckdb|mase)_",
              class(e)))
}

.withDuckDBError <- function(expr, action) {
    withCallingHandlers(
        expr,
        error = function(e) {
            if (.isSuiteCondition(e))
                return()
            text <- paste(conditionMessage(e), paste(class(e), collapse = " "))
            if (!grepl("duckdb|dbplyr|Failed to collect|Error type:|Binder Error|Conversion Error|Out of Range|Invalid Input|Catalog Error|Parser Error|IO Error|Out of Memory",
                       text))
                return()
            s <- .duckdbErrorSummary(e)
            e <- .redactCondition(e)
            .stopClassed(if (!is.null(s$type)) paste0("duckdb_", s$type),
                         sprintf("DuckDB could not %s: %s", redactSecrets(action), s$message),
                         parent = e)
        })
}

.maxValuesInfo <- function() {
    limit <- getOption("DuckDBDataFrame.max_values")
    if (!is.null(limit)) {
        if (!is.numeric(limit) || length(limit) != 1L || is.na(limit))
            stop("option 'DuckDBDataFrame.max_values' must be a single number")
        return(list(limit = limit, source = "option"))
    }
    budget <- .rBudgetBytes()
    if (is.null(budget))
        return(list(limit = .FALLBACK_MAX_VALUES, source = "fallback"))
    list(limit = .defaultMaxValues(), source = "derived",
         ceiling = .memoryCeilingBytes())
}

.maxValuesSourceText <- function(info) {
    switch(info[["source"]],
           option   = "options(DuckDBDataFrame.max_values)",
           derived  = sprintf("a quarter of the %.1f GB of memory that this session can use",
                              info[["ceiling"]] / 2^30),
           fallback = "the default, since the memory of this machine could not be detected")
}

#' The Limit on Values Collected into R
#'
#' @description
#' The most values that a call which brings a table or an array into R memory
#' (\code{as.data.frame()}, \code{as.vector()} of a column, \code{as.matrix()} of
#' an array) will collect. A larger call is refused before it runs.
#'
#' @details
#' \code{options(DuckDBDataFrame.max_values = n)} sets it, and \code{Inf} turns the
#' check off. Without the option it is a quarter of the memory that the session can
#' use (the most restrictive of the SLURM allocation, the cgroup limit and physical
#' RAM), as a number of doubles, so a job with 64 GB allows 2e9 values and a job
#' with 4 GB allows 1.3e8. Where that memory cannot be detected (for example on
#' macOS) it is \code{5e8}, which is 4 GB of doubles. DuckDB's own memory limit is
#' 80\% of the same memory, and spills to disk past it; the two are shares of one
#' memory, and DuckDB's is a limit and not a reservation.
#'
#' @return A single number.
#'
#' @seealso \code{\link{DuckDBConnection}} for the memory limit of the DuckDB engine.
#'
#' @examples
#' maxValues()
#' old <- options(DuckDBDataFrame.max_values = 1e6)
#' maxValues()
#' options(old)
#'
#' @export
maxValues <- function() {
    .maxValuesInfo()[["limit"]]
}

# The number of values that a collection of 'n' rows of 'x' holds is checked
# against the limit, so that an object that does not fit in memory is refused
# with a message and not by the operating system.
.checkCollectSize <- function(x, n) {
    info <- .maxValuesInfo()
    limit <- info[["limit"]]
    values <- as.numeric(n) * (length(x@datacols) + length(x@keycols))
    if (values > limit) {
        .stopClassed("duckdbdataframe_too_large", sprintf(
            paste0("collecting %s rows of %d columns would put %s values in memory, ",
                   "about %.1f GB, and the limit is %s (%s). Select fewer rows or columns, ",
                   "compute in DuckDB (an aggregate, or head()), or raise the limit with ",
                   "options(DuckDBDataFrame.max_values = ...)."),
            format(n, big.mark = ",", scientific = FALSE),
            length(x@datacols) + length(x@keycols),
            format(values, big.mark = ",", scientific = FALSE),
            values * 8 / 2^30,
            format(limit, big.mark = ",", scientific = FALSE),
            .maxValuesSourceText(info)))
    }
    invisible(x)
}

### The test for a NaN that every query of the package uses. DuckDB 2.0.1 folds
### isnan(x) to FALSE when the statistics of a Parquet column, which leave the
### NaN out, say that its smallest and largest values differ (the column 2, NaN,
### 3, 5), and the printf() test that dbplyr writes for is.nan() is folded to
### FALSE when they say the column has one value (2, NaN, 2), so a comparison
### with a constant, a sum or a minimum was computed as if the NaN were a
### number. The text of a double is not known to the statistics, so a NaN that
### goes through VARCHAR and back is found in every case. An NA is not a NaN.
.sqlIsNaN <- function(expr) {
    call("coalesce", call("isnan", call("as.double", call("as.character", expr))), FALSE)
}

### CASE WHEN cond THEN yes ELSE no END, for a condition that is never NULL
### (every .sqlIsNaN() is wrapped in coalesce(), and so are the tests built from
### it). dbplyr writes ifelse(cond, yes, no) as CASE WHEN cond THEN yes WHEN NOT
### cond THEN no END, which carries the whole test twice, and a test that is
### NULL would give NULL there where ELSE would give 'no'. Use it only where the
### condition cannot be NULL, so that both forms agree.
.ifElse <- function(cond, yes, no) {
    call("case_when", call("~", cond, yes), call("~", TRUE, no))
}
