# What a failure says, how a very large collection is refused, and a dry run
# of a write that agrees with the write.

.diag_table <- function(extra = NULL) {
    d <- data.frame(id = c("a", "b", "c"), v = c(3, 1, 2), n = c(1L, 2L, NA))
    if (!is.null(extra))
        d <- cbind(d, extra, stringsAsFactors = FALSE)
    path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(d, path)
    list(path = path, table = DuckDBDataFrame(path, datacols = setdiff(names(d), "id"), keycol = "id"))
}

test_that("an error of DuckDB is a classed condition whose message is the cause", {
    d <- .diag_table()
    on.exit(unlink(d$path))
    big <- DuckDBDataFrame(d$path, datacols = "n", keycol = "id")[["n"]] * 2000000000L
    err <- tryCatch(as.vector(big), error = function(e) e)
    expect_s3_class(err, "duckdbdataframe_error")
    expect_s3_class(err, "duckdb_out_of_range")
    expect_match(conditionMessage(err), "^DuckDB could not read the values: ")
    expect_match(conditionMessage(err), "Overflow")
    # the query and the stack of messages are not the message, and the original is kept
    expect_false(grepl("SELECT|Backtrace|Caused by", conditionMessage(err)))
    expect_s3_class(err$parent, "error")
    expect_identical(sum(grepl("\n", conditionMessage(err), fixed = TRUE)), 0L)
})

test_that("an error that is not from DuckDB is left as it is", {
    expect_error(.withDuckDBError(stop("plain"), "do it"), "^plain$")
    err <- tryCatch(.withDuckDBError(stop("plain"), "do it"), error = function(e) e)
    expect_false(inherits(err, "duckdbdataframe_error"))
})

test_that("a failed write is a classed condition as well", {
    d <- .diag_table()
    on.exit(unlink(d$path))
    big <- DuckDBDataFrame(d$path, datacols = "n", keycol = "id")[["n"]] * 2000000000L
    out <- tempfile()
    on.exit(unlink(out, recursive = TRUE), add = TRUE)
    err <- tryCatch(writeDuckDBTableParquet(big@table, out), error = function(e) e)
    expect_s3_class(err, "duckdbdataframe_error")
    expect_match(conditionMessage(err), "^DuckDB could not write the Parquet file: ")
})

test_that("a collection of too many values is refused before it is run", {
    d <- .diag_table()
    on.exit(unlink(d$path))
    old <- options(DuckDBDataFrame.max_values = 5)
    on.exit(options(old), add = TRUE)
    err <- tryCatch(as.data.frame(d$table), error = function(e) e)
    expect_s3_class(err, "duckdbdataframe_too_large")
    # a handler for the errors of the package sees this one too, and it is not
    # wrapped as an error of DuckDB when it passes through one
    expect_s3_class(err, "duckdbdataframe_error")
    expect_identical(class(err)[1:2], c("duckdbdataframe_too_large", "duckdbdataframe_error"))
    expect_identical(class(tryCatch(DuckDBDataFrame:::.withDuckDBError(stop(err), "read"),
                                    error = function(e) e))[1L],
                     "duckdbdataframe_too_large")
    expect_match(conditionMessage(err), "3 rows of 3 columns would put 9 values in memory")
    expect_match(conditionMessage(err), "DuckDBDataFrame.max_values")
    expect_s3_class(as.data.frame(head(d$table, 1L)), "data.frame")
    options(DuckDBDataFrame.max_values = Inf)
    expect_identical(nrow(as.data.frame(d$table)), 3L)
    options(DuckDBDataFrame.max_values = "many")
    expect_error(as.data.frame(d$table), "single number")
})

test_that("the dry run reports what the write writes, and what it refuses", {
    d <- .diag_table()
    on.exit(unlink(d$path))
    rep <- checkWritable(d$table)
    expect_s3_class(rep, "checkWritable")
    expect_true(rep$writable)
    res <- writeDuckDBTableParquet(d$table, tempfile())
    expect_identical(rep$columns, names(arrow::read_parquet(res$path)))
    expect_output(print(rep), "writable, with the columns: __index__, __name__, v, n")

    clash <- .diag_table(data.frame(`__INDEX__` = c(7, 8, 9), check.names = FALSE))
    on.exit(unlink(clash$path), add = TRUE)
    bad <- checkWritable(clash$table)
    expect_false(bad$writable)
    expect_match(bad$problems, "the row index")
    expect_error(writeDuckDBTableParquet(clash$table, tempfile()), bad$problems, fixed = TRUE)
    expect_output(print(bad), "not writable")
    # without an index the name is free, and the report says so
    expect_true(checkWritable(clash$table, indexcol = NULL)$writable)
})

test_that("the conditions of the package are made in one place", {
    mk <- DuckDBDataFrame:::.packageCondition
    cond <- mk("error", "duckdbdataframe_x", "a message", file = "f")
    expect_identical(class(cond), c("duckdbdataframe_x", "error", "condition"))
    expect_identical(conditionMessage(cond), "a message")
    expect_null(conditionCall(cond))
    expect_identical(cond$file, "f")
    err <- tryCatch(DuckDBDataFrame:::.stopClassed("duckdbdataframe_x", "boom", parent = 1L),
                    error = function(e) e)
    expect_identical(class(err), c("duckdbdataframe_x", "duckdbdataframe_error", "error", "condition"))
    expect_identical(err$parent, 1L)
    # a class that is already the last one is not repeated
    err2 <- tryCatch(DuckDBDataFrame:::.stopClassed("duckdbdataframe_error", "boom"),
                     error = function(e) e)
    expect_identical(class(err2), c("duckdbdataframe_error", "error", "condition"))
    w <- tryCatch(DuckDBDataFrame:::.warnClassed("duckdbdataframe_w", "careful"),
                  warning = function(w) w)
    expect_identical(class(w), c("duckdbdataframe_w", "warning", "condition"))
})

test_that("an error that another package of the suite raised is not taken for an error of DuckDB", {
    # "duckdb" is in the name of every class of the suite, and in the words of many
    # messages, which is what made a classed error of BiocDuckDB come out of the
    # wrapper as "DuckDB could not read" with the class of this package
    for (cls in c("biocduckdb_argument_error", "duckdbarray_unsupported", "mase_error",
                  "duckdbspatial_error", "duckdbgranges_error", "duckdbdataframe_x")) {
        cond <- structure(class = c(cls, "error", "condition"),
                          list(message = "the duckdb file is not what it says", call = NULL))
        err <- tryCatch(DuckDBDataFrame:::.withDuckDBError(stop(cond), "read"),
                        error = function(e) e)
        expect_identical(class(err)[1L], cls, info = cls)
        expect_identical(conditionMessage(err), "the duckdb file is not what it says", info = cls)
        expect_null(err$parent)
    }
    # an error of the engine is still taken
    err <- tryCatch(DuckDBDataFrame:::.withDuckDBError(
        stop("Conversion Error: duckdb could not cast"), "read"), error = function(e) e)
    expect_s3_class(err, "duckdbdataframe_error")
    expect_match(conditionMessage(err), "^DuckDB could not read: ")
})
