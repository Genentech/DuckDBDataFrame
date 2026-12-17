# Statements whose answer is already known are not sent: the key positions of
# dense integer keys are arithmetic on the key, not a table of positions.

.n_stmts <- function(expr) {
    old <- options(.nstm = 0L)
    on.exit(options(old), add = TRUE)
    suppressMessages(trace("dbSendQuery", where = asNamespace("DBI"), print = FALSE,
                           tracer = quote(options(.nstm = getOption(".nstm") + 1L))))
    on.exit(suppressMessages(untrace("dbSendQuery", where = asNamespace("DBI"))), add = TRUE)
    force(expr)
    getOption(".nstm")
}

.ka_df <- function(n = 300L) {
    set.seed(3)
    d <- data.frame(id = seq_len(n), a = round(runif(n), 2), b = round(rnorm(n), 2),
                    g = sample(letters[1:4], n, TRUE), stringsAsFactors = FALSE)
    d$a[7L] <- NaN
    d$b[9L] <- NA
    p <- tempfile(fileext = ".parquet")
    arrow::write_parquet(d, p)
    list(path = p, data = d)
}

test_that("unique() of dense, gapped, negative, integer64 and unsorted-request keys agrees with base R", {
    set.seed(5)
    mk <- function(k) {
        d <- data.frame(k = k, g = sample(letters[1:4], length(k), TRUE),
                        h = sample(1:3, length(k), TRUE), stringsAsFactors = FALSE)
        p <- tempfile(fileext = ".parquet"); arrow::write_parquet(d, p)
        list(d = d, p = p)
    }
    ks <- list(dense = 1:200, offset = 1000:1199, negative = -100:99,
               gap = c(1:50, 52:200), int64 = bit64::as.integer64(1:200) + 3e9,
               single = 1L)
    for (nm in names(ks)) {
        f <- mk(ks[[nm]]); on.exit(unlink(f$p), add = TRUE)
        t <- DuckDBDataFrame(f$p, datacols = c("g", "h"), keycol = "k")
        for (fl in c(FALSE, TRUE)) {
            u <- unique(t, fromLast = fl)
            keep <- !duplicated(f$d[c("g", "h")], fromLast = fl)
            got <- as.data.frame(u)
            expect_identical(got$g, f$d$g[keep], info = nm)
            expect_identical(got$h, f$d$h[keep], info = nm)
        }
        expect_identical(duplicated(t), duplicated(f$d[c("g", "h")]), info = nm)
    }
})

test_that("unique() of a dense keyed table sends no table of positions", {
    f <- .ka_df(2000L); on.exit(unlink(f$path), add = TRUE)
    k <- DuckDBDataFrame(f$path, datacols = c("a", "g"), keycol = "id")
    invisible(unique(k[, "g", drop = FALSE]))
    # one statement to summarize the keys at most, and none to register a table
    expect_lte(.n_stmts(u <- unique(k[, "g", drop = FALSE])), 2L)
    expect_identical(as.data.frame(u)$g, unique(f$data$g))
})
