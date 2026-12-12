# What a column of each DuckDB type is in R: coltypes() says it, and it is the
# class that the values are collected as.

.sql_table <- function(select) {
    dplyr::tbl(acquireDuckDBConn(), dbplyr::sql(select))
}

test_that("every DuckDB type has an R type, and it is what is collected", {
    cases <- list(
        list("BOOLEAN", "TRUE::BOOLEAN", "logical", "logical"),
        list("TINYINT", "1::TINYINT", "integer", "integer"),
        list("SMALLINT", "1::SMALLINT", "integer", "integer"),
        list("INTEGER", "1::INTEGER", "integer", "integer"),
        list("UTINYINT", "1::UTINYINT", "integer", "integer"),
        list("USMALLINT", "1::USMALLINT", "integer", "integer"),
        list("BIGINT", "1::BIGINT", "integer64", "integer64"),
        list("UINTEGER", "1::UINTEGER", "integer64", "numeric"),
        list("HUGEINT", "5::HUGEINT", "double", "numeric"),
        list("UHUGEINT", "5::UHUGEINT", "double", "numeric"),
        list("FLOAT", "1.5::FLOAT", "double", "numeric"),
        list("DOUBLE", "1.5::DOUBLE", "double", "numeric"),
        list("DECIMAL", "1.5::DECIMAL(10, 2)", "double", "numeric"),
        list("VARCHAR", "'a'::VARCHAR", "character", "character"),
        list("DATE", "DATE '2024-01-02'", "Date", "Date"),
        list("TIMESTAMP", "TIMESTAMP '2024-01-02 03:04:05'", "POSIXct", "POSIXct"),
        list("TIMESTAMPTZ", "TIMESTAMPTZ '2024-01-02 03:04:05+00'", "POSIXct", "POSIXct"),
        list("TIMESTAMP_S", "TIMESTAMP_S '2024-01-02 03:04:05'", "POSIXct", "POSIXct"),
        list("TIMESTAMP_MS", "TIMESTAMP_MS '2024-01-02 03:04:05.123'", "POSIXct", "POSIXct"),
        list("TIMESTAMP_NS", "TIMESTAMP_NS '2024-01-02 03:04:05.123456'", "POSIXct", "POSIXct"),
        list("TIME", "TIME '01:02:03'", "difftime", "difftime"),
        list("TIMETZ", "TIMETZ '01:02:03+00'", "difftime", "difftime"),
        list("INTERVAL", "INTERVAL 3 DAY", "difftime", "difftime"),
        list("UUID", "UUID '12345678-1234-5678-1234-567812345678'", "character", "character"),
        list("BLOB", "'ab'::BLOB", "raw", "list"),
        list("STRUCT", "{'a': 1}", "list", "data.frame"),
        list("MAP", "MAP {'k': 1}", "list", "list"))
    for (case in cases) {
        x <- suppressWarnings(DuckDBTable(.sql_table(sprintf("SELECT 1 AS id, %s AS v", case[[2L]])),
                                          datacols = "v", keycols = "id"))
        expect_identical(unname(coltypes(x)), case[[3L]], info = case[[1L]])
        got <- suppressWarnings(as.data.frame(x)[["v"]])
        expect_true(inherits(got, case[[4L]]) || is(got, case[[4L]]), info = case[[1L]])
        expect_no_error(capture.output(show(x)))
    }
})

test_that("a column of a type that has no R type is an error that names it", {
    x <- NULL
    expect_error(
        coltypes(DuckDBTable(.sql_table("SELECT 1 AS id, 'a'::ENUM('a', 'b') AS v"),
                             datacols = "v", keycols = "id")),
        "unsupported DuckDB type: enum")
})

test_that("a column of a type that has an R type can be shown, and the head taken", {
    path <- tempfile(fileext = ".parquet")
    on.exit(unlink(path))
    con <- DBI::dbConnect(duckdb::duckdb())
    on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE, after = FALSE)
    DBI::dbExecute(con, sprintf(paste0(
        "COPY (SELECT 1 AS id, TIMESTAMPTZ '2024-01-02 03:04:05+00' AS tz, ",
        "UUID '12345678-1234-5678-1234-567812345678' AS u) TO '%s' (FORMAT PARQUET)"), path))
    x <- DuckDBDataFrame(path, keycol = "id")
    expect_no_error(capture.output(show(x)))
    expect_identical(nrow(head(x, 2L)), 1L)
    expect_identical(unname(coltypes(x)[c("tz", "u")]), c("POSIXct", "character"))
})

test_that("an unsigned 64-bit integer past 2^63 wraps, after one warning when it is opened", {
    x <- NULL
    expect_warning(
        x <- DuckDBTable(.sql_table("SELECT 1 AS id, 9223372036854775813::UBIGINT AS v"),
                         datacols = "v", keycols = "id"),
        "unsigned 64-bit -> signed integer64")
    expect_identical(unname(coltypes(x)), "integer64")
    expect_identical(as.character(as.data.frame(x)[["v"]]), "-9223372036854775803")
})
