# An ordered factor follows its level order. An unordered factor has none.

.factor_col <- function(labels, levels, ordered) {
    path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(data.frame(id = letters[seq_along(labels)], ct = labels), path)
    list(path = path,
         col = DuckDBDataFrame(
             path, datacols = "ct", keycol = "id",
             collevels = list(ct = list(levels = levels, ordered = ordered)))[["ct"]],
         factor = if (ordered) ordered(labels, levels = levels) else factor(labels, levels = levels))
}

test_that("an ordered factor compares and aggregates in level order", {
    lev <- c("low", "med", "high")
    got <- .factor_col(c("low", "high", "med", "low"), lev, TRUE)
    on.exit(unlink(got$path))
    x <- got$col
    f <- got$factor

    expect_identical(min(x), min(f))
    expect_identical(max(x), max(f))
    expect_identical(range(x), range(f))
    expect_identical(unname(as.vector(x < "med")), unname(f < "med"))
    expect_identical(unname(as.vector(x <= "med")), unname(f <= "med"))
    expect_identical(unname(as.vector(x > "med")), unname(f > "med"))
    expect_identical(unname(as.vector(x >= "high")), unname(f >= "high"))
    expect_identical(unname(as.vector("med" < x)), unname("med" < f))
    expect_identical(unname(as.vector(x < "nope")), unname(f < "nope"))

    expect_identical(as.vector(table(x)), as.vector(table(f)))
    expect_identical(names(table(x)), names(table(f)))
})

test_that("table of a factor keeps unused levels, and a missing value stays missing", {
    lev <- c("low", "med", "high")
    got <- .factor_col(c("low", NA, "low"), lev, TRUE)
    on.exit(unlink(got$path))
    x <- got$col
    f <- got$factor

    expect_identical(min(x), min(f))
    expect_identical(min(x, na.rm = TRUE), min(f, na.rm = TRUE))
    expect_identical(unname(as.vector(x < "med")), unname(f < "med"))
    expect_identical(as.vector(table(x)), as.vector(table(f)))
    expect_identical(names(table(x)), names(table(f)))
    expect_identical(as.vector(table(x, useNA = "ifany")),
                     as.vector(table(f, useNA = "ifany")))
    expect_identical(names(table(x, useNA = "ifany")),
                     names(table(f, useNA = "ifany")))
})

test_that("an unordered factor does not compare or take min and max", {
    got <- .factor_col(c("b", "a", "b", NA), c("a", "b", "c"), FALSE)
    on.exit(unlink(got$path))
    x <- got$col

    expect_warning(res <- x < "b", "not meaningful for factors")
    expect_identical(unname(as.vector(res)), rep(NA, 4L))
    expect_error(min(x), "not meaningful for factors")
    expect_error(max(x), "not meaningful for factors")
    expect_error(range(x), "not meaningful for factors")

    tab <- table(x)
    expect_identical(as.vector(tab), c(1L, 2L, 0L))
    expect_identical(names(tab), c("a", "b", "c"))
})
