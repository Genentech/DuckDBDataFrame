# 64 bit integers are narrowed only when every value fits, a factor column
# converts the way a factor does, a resource that cannot be read says which one
# and why, a setting that DuckDB refuses is said, and a secret in a URL is not
# repeated in a message.

.i64_file <- function() {
    i64 <- function(x) arrow::Array$create(bit64::as.integer64(x), arrow::int64())
    path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(arrow::arrow_table(
        k = c("a", "b", "c"),
        small = i64(c(1, 2, NA)),
        low = i64(c(-5e9, 1, 2)),
        high = i64(c(1, 2, 5e9)),
        edge = i64(c(-.Machine$integer.max, 0, .Machine$integer.max)),
        below = i64(c(-2^31, 0, 1)),
        none = i64(c(NA, NA, NA))), path)
    path
}

test_that("a 64 bit column is an integer only when every value fits in one", {
    path <- .i64_file()
    on.exit(unlink(path))
    x <- DuckDBDataFrame(path, keycol = "k")
    # no warning, whatever the values
    expect_no_warning(df <- as.data.frame(x))
    expect_type(df$small, "integer")
    expect_identical(df$small, c(1L, 2L, NA))
    expect_s3_class(df$low, "integer64")
    expect_identical(as.character(df$low), c("-5000000000", "1", "2"))
    expect_s3_class(df$high, "integer64")
    expect_identical(as.character(df$high), c("1", "2", "5000000000"))
    # the ends of the range of an integer fit; the lowest integer is NA in R
    expect_identical(df$edge, c(-.Machine$integer.max, 0L, .Machine$integer.max))
    expect_s3_class(df$below, "integer64")
    # a column with nothing in it is an integer, and bit64 has no summary to warn about
    expect_identical(df$none, rep(NA_integer_, 3L))
})

test_that(".fitsInteger agrees with the range of an R integer", {
    fits <- DuckDBDataFrame:::.fitsInteger
    i64 <- bit64::as.integer64
    expect_false(fits(1:3))
    expect_false(fits(c(1, 2)))
    expect_true(fits(i64(c(1, NA))))
    expect_true(fits(i64(c(NA, NA))))
    expect_true(fits(i64(character())))
    expect_false(fits(i64(c(-2147483648, 1))))
    expect_true(fits(i64(c(-2147483647, 2147483647))))
    expect_false(fits(i64(2147483648)))
})

.factor_table <- function() {
    path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(data.frame(k = c("a", "b", "c", "d"),
                                    ct = c("u", "v", "u", NA)), path)
    list(path = path,
         table = DuckDBDataFrame(path, keycol = "k",
                                 collevels = list(ct = list(levels = c("u", "v"),
                                                            ordered = FALSE))))
}

test_that("a factor column converts the way a factor does", {
    f <- .factor_table()
    on.exit(unlink(f$path))
    col <- f$table[["ct"]]
    expect_s3_class(as.vector(col), "factor")
    expect_identical(unname(as.vector(col)), factor(c("u", "v", "u", NA), levels = c("u", "v")))
    expect_identical(as.vector(col, "character"), c(a = "u", b = "v", c = "u", d = NA))
    expect_identical(as.character(col), c(a = "u", b = "v", c = "u", d = NA))
    expect_identical(as.vector(col, "integer"), c(a = 1L, b = 2L, c = 1L, d = NA))
    expect_identical(unname(as.integer(col)), c(1L, 2L, 1L, NA))
    expect_identical(unname(as.factor(col)), factor(c("u", "v", "u", NA), levels = c("u", "v")))
    expect_identical(names(as.vector(col, "character")), c("a", "b", "c", "d"))
    # the labels are the ids that a grouping by this column needs
    expect_identical(unname(as.character(col)[!is.na(as.character(col))]), c("u", "v", "u"))
})

test_that("a character column still converts by mode", {
    path <- tempfile(fileext = ".parquet")
    on.exit(unlink(path))
    arrow::write_parquet(data.frame(k = c("a", "b"), s = c("1", "2")), path)
    col <- DuckDBDataFrame(path, keycol = "k")[["s"]]
    expect_identical(as.vector(col, "integer"), c(a = 1L, b = 2L))
    expect_identical(as.character(col), c(a = "1", b = "2"))
})

test_that("a resource that is not there or cannot be read is a classed error that names it", {
    dir <- tempfile("pkg")
    missing <- file.path(dir, "features")
    err <- tryCatch(DuckDBDataFrame(missing), error = function(e) e)
    expect_s3_class(err, "duckdbdataframe_missing")
    expect_s3_class(err, "duckdbdataframe_error")
    expect_match(conditionMessage(err), "does not exist")
    expect_match(conditionMessage(err), "features", fixed = TRUE)
    expect_false(grepl("Parser Error|SELECT", conditionMessage(err)))

    empty <- tempfile("empty")
    dir.create(empty)
    on.exit(unlink(c(dir, empty), recursive = TRUE), add = TRUE)
    err <- tryCatch(DuckDBDataFrame(empty), error = function(e) e)
    expect_s3_class(err, "duckdbdataframe_missing")
    expect_match(conditionMessage(err), "has no Parquet files")
})

test_that("a damaged Parquet file is a classed error with the file in its message", {
    bad <- tempfile(fileext = ".parquet")
    on.exit(unlink(bad))
    writeBin(as.raw(1:80), bad)
    err <- tryCatch(DuckDBDataFrame(bad), error = function(e) e)
    expect_s3_class(err, "duckdbdataframe_error")
    expect_match(conditionMessage(err), "^DuckDB could not open '")
    expect_match(conditionMessage(err), basename(bad), fixed = TRUE)
    expect_false(grepl("SELECT|Using SQL", conditionMessage(err)))

    # a directory with a truncated part, the usual damage of an interrupted copy
    dir <- tempfile("trunc")
    dir.create(dir)
    on.exit(unlink(dir, recursive = TRUE), add = TRUE)
    good <- file.path(dir, "part-0.parquet")
    arrow::write_parquet(data.frame(k = letters[1:3], v = 1:3), good)
    writeBin(readBin(good, "raw", 40L), good)
    err <- tryCatch(DuckDBDataFrame(dir), error = function(e) e)
    expect_s3_class(err, "duckdbdataframe_error")
    expect_match(conditionMessage(err), basename(dir), fixed = TRUE)
})

test_that("a directory with parquet files and an incomplete marker is still refused as incomplete", {
    dir <- tempfile("inc")
    dir.create(dir)
    on.exit(unlink(dir, recursive = TRUE))
    arrow::write_parquet(data.frame(k = "a", v = 1L), file.path(dir, "part-0.parquet"))
    file.create(file.path(dir, "_INCOMPLETE"))
    expect_error(DuckDBDataFrame(dir), "marked incomplete")
})

test_that("secrets of a URL are taken out of a message", {
    redact <- redactSecrets
    expect_identical(redact("http://user:PASSW0RD@host:9/pkg"), "http://***@host:9/pkg")
    # no value of a URL's query or fragment is kept: a list of the names of the
    # parameters that hold a secret cannot be complete
    expect_identical(redact("https://h/p?a=1&X-Amz-Signature=SIGSECRET&b=2"),
                     "https://h/p?a=***&X-Amz-Signature=***&b=***")
    for (key in c("client_secret", "refresh_token", "id_token", "auth_token", "password",
                  "secret", "sas", "code", "anything_else")) {
        expect_identical(redact(sprintf("https://h/p?%s=abc", key)),
                         sprintf("https://h/p?%s=***", key), info = key)
    }
    expect_identical(redact("https://h/p#access_token=abc&state=x"),
                     "https://h/p#access_token=***&state=***")
    # a password with a "/" in it, which a secret key of AWS has, and a port, which is not one
    expect_identical(redact("s3://AKIA:Sec/ret+key@bkt/x"), "s3://***@bkt/x")
    expect_identical(redact("https://host:8080/path@v1"), "https://host:8080/path@v1")
    expect_identical(redact("an error at https://h/p?sig=Q (retrying)"),
                     "an error at https://h/p?sig=*** (retrying)")
    expect_identical(redact("s3://bucket/key?X-Amz-Security-Token=TOK"),
                     "s3://bucket/key?X-Amz-Security-Token=***")
    # a path that was escaped for a glob keeps its shape
    expect_identical(redact("https://h/p[?]sig=Q&a=1"), "https://h/p[?]sig=***&a=***")
    expect_identical(redact("TOKEN=x?key=ABC"), "TOKEN=x?key=***")
    # text without a secret is not changed
    for (txt in c("s3://bucket/path@v1/data", "/local/dir?x=1", "no url at all",
                  "https://example.org/a/b.parquet", NA_character_)) {
        expect_identical(redact(txt), txt)
    }
    expect_identical(redact(character()), character())
})

test_that("a failed read of a URL does not repeat its user, password or signature", {
    url <- "http://user:PASSW0RD@127.0.0.1:9/pkg?X-Amz-Signature=SIGSECRET"
    err <- tryCatch(DuckDBDataFrame(url), error = function(e) e)
    expect_s3_class(err, "duckdbdataframe_error")
    seen <- function(cnd) {
        out <- paste(conditionMessage(cnd), collapse = "\n")
        if (!is.null(cnd$parent)) out <- paste(out, seen(cnd$parent))
        out
    }
    expect_false(grepl("PASSW0RD|SIGSECRET", seen(err)))
})

test_that("a setting that DuckDB refuses is a warning that names it", {
    conn <- DBI::dbConnect(duckdb::duckdb(), shared_home = FALSE)
    on.exit(DBI::dbDisconnect(conn, shutdown = TRUE))
    old <- options(DuckDBDataFrame.memory_limit = "garbage",
                   DuckDBDataFrame.threads = "abc")
    on.exit(options(old), add = TRUE, after = FALSE)
    warns <- list()
    withCallingHandlers(
        configureOutOfCore(conn),
        warning = function(w) {
            warns[[length(warns) + 1L]] <<- w
            invokeRestart("muffleWarning")
        })
    msgs <- vapply(warns, conditionMessage, "")
    expect_true(all(vapply(warns, inherits, NA, "duckdbdataframe_config_warning")))
    expect_true(any(grepl("'memory_limit' = 'garbage'", msgs, fixed = TRUE)))
    expect_true(any(grepl("'threads' = 'abc'", msgs, fixed = TRUE)))
})

test_that("a value that is accepted is applied without a warning", {
    conn <- DBI::dbConnect(duckdb::duckdb(), shared_home = FALSE)
    on.exit(DBI::dbDisconnect(conn, shutdown = TRUE))
    old <- options(DuckDBDataFrame.memory_limit = "512MB", DuckDBDataFrame.threads = 2L)
    on.exit(options(old), add = TRUE, after = FALSE)
    expect_no_warning(configureOutOfCore(conn))
    expect_equal(as.integer(DBI::dbGetQuery(conn, "SELECT current_setting('threads') AS v")$v), 2L)
})

test_that("a value with a quote cannot end the string of a setting, and a secret is not named", {
    conn <- DBI::dbConnect(duckdb::duckdb(), shared_home = FALSE)
    on.exit(DBI::dbDisconnect(conn, shutdown = TRUE))
    dir <- file.path(tempfile(), "ext'dir")
    dir.create(dir, recursive = TRUE)
    on.exit(unlink(dirname(dir), recursive = TRUE), add = TRUE)
    set <- DuckDBDataFrame:::.setDuckDBOption
    expect_no_warning(set(conn, "extension_directory", dir))
    expect_identical(DBI::dbGetQuery(conn, "SELECT current_setting('extension_directory') AS v")$v,
                     dir)
    w <- tryCatch(set(conn, "no_such_setting_exists", "SECRETVALUE", secret = TRUE),
                  warning = function(w) w)
    expect_s3_class(w, "duckdbdataframe_config_warning")
    expect_match(conditionMessage(w), "no_such_setting_exists", fixed = TRUE)
    expect_false(grepl("SECRETVALUE", conditionMessage(w)))
    w <- tryCatch(set(conn, "no_such_setting_exists", "shownvalue"), warning = function(w) w)
    expect_match(conditionMessage(w), "shownvalue", fixed = TRUE)
})
