# A logical column is 0 and 1 to base R. DuckDB has no sum, mean, product,
# variance or quantile of a BOOLEAN, so these are taken of the column as an
# integer; the result is what base R gives.

.lgl_table <- function(df, datacols) {
    path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(df, path)
    DuckDBDataFrame(path, datacols = datacols, keycol = "id")
}

test_that("sum, mean, prod, var and sd of a logical column follow base R", {
    v <- c(TRUE, FALSE, TRUE, NA, TRUE, FALSE)
    x <- .lgl_table(data.frame(id = sprintf("k%d", seq_along(v)), b = v), "b")[["b"]]
    for (na.rm in c(FALSE, TRUE)) {
        expect_identical(sum(x, na.rm = na.rm), sum(v, na.rm = na.rm))
        expect_equal(mean(x, na.rm = na.rm), mean(v, na.rm = na.rm))
        expect_equal(prod(x, na.rm = na.rm), prod(v, na.rm = na.rm))
        expect_equal(var(x, na.rm = na.rm), var(v, na.rm = na.rm))
        expect_equal(sd(x, na.rm = na.rm), sd(v, na.rm = na.rm))
    }
    expect_type(sum(x, na.rm = TRUE), "integer")
})

test_that("the sum of a comparison counts the rows that satisfy it", {
    n <- c(1L, 2L, 3L, 4L, NA)
    x <- .lgl_table(data.frame(id = sprintf("k%d", seq_along(n)), n = n), "n")[["n"]]
    expect_identical(sum(x > 2L, na.rm = TRUE), 2L)
    expect_equal(mean(x > 2L, na.rm = TRUE), 0.5)
    expect_identical(sum(is.na(x)), 1L)
    expect_identical(sum(x > 2L), NA_integer_)
})

test_that("the median of an even number of logicals is a fraction, as in base R", {
    v <- c(TRUE, FALSE, TRUE, FALSE)
    x <- .lgl_table(data.frame(id = sprintf("k%d", seq_along(v)), b = v), "b")[["b"]]
    expect_equal(median(x), median(v))
    expect_equal(unname(quantile(x)), unname(quantile(v)))
    expect_equal(IQR(x), IQR(v))
    expect_equal(mad(x), mad(v))
})

test_that("the minimum, maximum, any and all of a logical column are unchanged", {
    v <- c(TRUE, FALSE, TRUE)
    x <- .lgl_table(data.frame(id = sprintf("k%d", seq_along(v)), b = v), "b")[["b"]]
    expect_identical(min(x), FALSE)
    expect_identical(max(x), TRUE)
    expect_identical(any(x), TRUE)
    expect_identical(all(x), FALSE)
})
