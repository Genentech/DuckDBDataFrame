# The limit on values that a call collects into R: the option, else a quarter of
# the memory that the session can use (as a number of doubles), else 5e8 where that
# memory cannot be detected.

skip_if_not_installed("arrow")

.gb <- function(n) n * 2^30

test_that("without the option the limit is a quarter of the memory, as doubles", {
    saved <- options(DuckDBDataFrame.max_values = NULL)
    on.exit(options(saved))
    testthat::local_mocked_bindings(.memoryCeilingBytes = function() .gb(64), .package = "DuckDBDataFrame")
    expect_identical(maxValues(), floor(.gb(64) * 0.25 / 8))   # about 2.1e9
    testthat::local_mocked_bindings(.memoryCeilingBytes = function() .gb(4), .package = "DuckDBDataFrame")
    expect_identical(maxValues(), floor(.gb(4) * 0.25 / 8))    # about 1.3e8
})

test_that("where the memory cannot be detected the limit is 5e8, as it was", {
    saved <- options(DuckDBDataFrame.max_values = NULL)
    on.exit(options(saved))
    testthat::local_mocked_bindings(.memoryCeilingBytes = function() NULL, .package = "DuckDBDataFrame")
    expect_identical(maxValues(), 5e8)
})

test_that("the option wins, and Inf turns the check off", {
    testthat::local_mocked_bindings(.memoryCeilingBytes = function() .gb(64), .package = "DuckDBDataFrame")
    old <- options(DuckDBDataFrame.max_values = 1000)
    on.exit(options(old))
    expect_identical(maxValues(), 1000)
    options(DuckDBDataFrame.max_values = Inf)
    expect_identical(maxValues(), Inf)
    options(DuckDBDataFrame.max_values = "many")
    expect_error(maxValues(), "must be a single number")
})

test_that("the refusal says where the limit came from", {
    f <- tempfile(fileext = ".parquet")
    on.exit(unlink(f))
    arrow::write_parquet(data.frame(a = 1:100, b = 1:100), f)
    x <- DuckDBDataFrame(f)

    old <- options(DuckDBDataFrame.max_values = 10)
    on.exit(options(old), add = TRUE)
    e <- tryCatch(as.data.frame(x), error = function(e) e)
    expect_s3_class(e, "duckdbdataframe_too_large")
    expect_match(conditionMessage(e), "the limit is 10 \\(options\\(DuckDBDataFrame.max_values\\)\\)")

    # derived from a small memory: 1 KB of memory leaves a quarter of 128 doubles' worth
    options(DuckDBDataFrame.max_values = NULL)
    testthat::local_mocked_bindings(.memoryCeilingBytes = function() 1024 * 8, .package = "DuckDBDataFrame")
    e <- tryCatch(as.data.frame(x), error = function(e) e)
    expect_s3_class(e, "duckdbdataframe_too_large")
    expect_match(conditionMessage(e), "a quarter of the 0.0 GB of memory that this session can use")

    # undetectable memory: 300 values are under 5e8
    testthat::local_mocked_bindings(.memoryCeilingBytes = function() NULL, .package = "DuckDBDataFrame")
    expect_identical(dim(as.data.frame(x)), c(100L, 2L))
})

test_that("the memory limit of the engine is still 80 percent of the same ceiling", {
    testthat::local_mocked_bindings(.memoryCeilingBytes = function() .gb(10), .package = "DuckDBDataFrame")
    expect_identical(DuckDBDataFrame:::.defaultMemoryLimit(), sprintf("%.0fB", floor(.gb(10) * 0.8)))
    testthat::local_mocked_bindings(.memoryCeilingBytes = function() NULL, .package = "DuckDBDataFrame")
    expect_null(DuckDBDataFrame:::.defaultMemoryLimit())
})
