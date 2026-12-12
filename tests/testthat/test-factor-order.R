# A factor column follows base R: an ordered factor compares and aggregates by
# the order of its levels, and an unordered factor has no order.

.factorColumn <- function(labels, levels, ordered, name = "ct") {
    path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(data.frame(id = letters[seq_along(labels)], ct = labels), path)
    col <- DuckDBDataFrame(
        path, datacols = "ct", keycol = "id",
        collevels = list(ct = list(levels = levels, ordered = ordered)))[["ct"]]
    f <- if (ordered) ordered(labels, levels = levels) else factor(labels, levels = levels)
    list(path = path, x = col, f = f)
}

.values <- function(x) unname(as.vector(x))

levels3 <- c("low", "med", "high")

test_that("an ordered factor compares in level order", {
    got <- .factorColumn(c("low", "high", "med", "low", NA), levels3, TRUE)
    on.exit(unlink(got$path))
    x <- got$x
    f <- got$f

    for (op in c("<", "<=", ">", ">=")) {
        fun <- match.fun(op)
        expect_identical(.values(fun(x, "med")), unname(fun(f, "med")), info = op)
        expect_identical(.values(fun("med", x)), unname(fun("med", f)), info = op)
    }
    expect_identical(.values(x < x), unname(f < f))
    expect_identical(.values(x == "med"), unname(f == "med"))
    expect_identical(.values(x != "med"), unname(f != "med"))
    # a label that is not a level, and a number, compare as NA
    expect_identical(.values(x < "nope"), unname(f < "nope"))
    expect_identical(.values(x < 2), unname(f < 2))
})

test_that("a comparison of ordered factors needs the same levels", {
    got <- .factorColumn(c("low", "high", "med"), levels3, TRUE)
    on.exit(unlink(got$path))
    path <- tempfile(fileext = ".parquet")
    on.exit(unlink(path), add = TRUE)
    arrow::write_parquet(data.frame(id = letters[1:3], a = c("low", "high", "med"),
                                    b = c("med", "med", "low")), path)
    same <- DuckDBDataFrame(path, datacols = c("a", "b"), keycol = "id", collevels = list(
        a = list(levels = levels3, ordered = TRUE), b = list(levels = levels3, ordered = TRUE)))
    expect_identical(.values(same[["a"]] < same[["b"]]),
                     unname(ordered(c("low", "high", "med"), levels3) <
                            ordered(c("med", "med", "low"), levels3)))

    other <- DuckDBDataFrame(path, datacols = c("a", "b"), keycol = "id", collevels = list(
        a = list(levels = levels3, ordered = TRUE),
        b = list(levels = rev(levels3), ordered = TRUE)))
    expect_error(other[["a"]] < other[["b"]], "level sets of factors are different")

    mixed <- DuckDBDataFrame(path, datacols = c("a", "b"), keycol = "id", collevels = list(
        a = list(levels = levels3, ordered = TRUE), b = list(levels = levels3, ordered = FALSE)))
    expect_error(mixed[["a"]] < mixed[["b"]], "comparison of these types is not implemented")
})

test_that("min, max and range of an ordered factor follow the levels", {
    got <- .factorColumn(c("low", "high", "med", "low"), levels3, TRUE)
    on.exit(unlink(got$path))
    x <- got$x
    f <- got$f
    expect_identical(min(x), min(f))
    expect_identical(max(x), max(f))
    expect_identical(range(x), range(f))

    withNA <- .factorColumn(c("low", NA, "med"), levels3, TRUE)
    on.exit(unlink(withNA$path), add = TRUE)
    expect_identical(min(withNA$x), min(withNA$f))
    expect_identical(range(withNA$x), range(withNA$f))
    expect_identical(min(withNA$x, na.rm = TRUE), min(withNA$f, na.rm = TRUE))
    expect_identical(range(withNA$x, na.rm = TRUE), range(withNA$f, na.rm = TRUE))

    allNA <- .factorColumn(c(NA, NA), levels3, TRUE)
    on.exit(unlink(allNA$path), add = TRUE)
    expect_warning(res <- min(allNA$x, na.rm = TRUE), "no non-missing arguments to min")
    expect_identical(res, suppressWarnings(min(allNA$f, na.rm = TRUE)))
    expect_warning(res <- max(allNA$x, na.rm = TRUE), "no non-missing arguments to max")
    expect_identical(res, suppressWarnings(max(allNA$f, na.rm = TRUE)))
})

test_that("the other summaries of an ordered factor are refused as in base R", {
    got <- .factorColumn(c("low", "high"), levels3, TRUE)
    on.exit(unlink(got$path))
    expect_error(sum(got$x), "'sum' not defined for ordered factors")
    expect_error(prod(got$x), "'prod' not defined for ordered factors")
    expect_error(sum(got$f), "'sum' not defined for ordered factors")
})

test_that("an unordered factor has no order", {
    got <- .factorColumn(c("b", "a", "b", NA), c("a", "b", "c"), FALSE)
    on.exit(unlink(got$path))
    x <- got$x
    f <- got$f

    expect_warning(res <- x < "b", "not meaningful for factors")
    expect_identical(.values(res), rep(NA, 4L))
    expect_warning(res <- x >= x, "not meaningful for factors")
    expect_identical(.values(res), unname(suppressWarnings(f >= f)))
    expect_error(min(x), "not meaningful for factors")
    expect_error(max(x), "not meaningful for factors")
    expect_error(range(x), "not meaningful for factors")
    expect_error(any(x), "not meaningful for factors")
    expect_error(min(f), "not meaningful for factors")

    # equality is by label
    expect_identical(.values(x == "b"), unname(f == "b"))
    expect_identical(.values(x != "b"), unname(f != "b"))
})

test_that("table follows the levels of a factor", {
    got <- .factorColumn(c("low", "high", "med", "low", NA), levels3, TRUE)
    on.exit(unlink(got$path))
    for (useNA in c("no", "ifany", "always")) {
        expect_identical(names(dimnames(table(got$x, useNA = useNA))), "ct")
        expect_identical(as.vector(table(got$x, useNA = useNA)),
                         as.vector(table(got$f, useNA = useNA)))
        expect_identical(dimnames(table(got$x, useNA = useNA))[[1L]],
                         dimnames(table(got$f, useNA = useNA))[[1L]])
    }

    # a level that does not occur is kept, and so is an unordered factor's order
    unused <- .factorColumn(c("b", "a", "b"), c("c", "b", "a"), FALSE)
    on.exit(unlink(unused$path), add = TRUE)
    tab <- table(unused$x)
    expect_identical(dimnames(tab)[[1L]], c("c", "b", "a"))
    expect_identical(as.vector(tab), c(0L, 2L, 1L))
})

test_that("a column that is not a factor is unchanged", {
    path <- tempfile(fileext = ".parquet")
    on.exit(unlink(path))
    arrow::write_parquet(data.frame(id = letters[1:3], v = c("b", "a", "c")), path)
    x <- DuckDBDataFrame(path, datacols = "v", keycol = "id")[["v"]]
    expect_identical(min(x), "a")
    expect_identical(.values(x < "b"), c(FALSE, TRUE, FALSE))
    expect_identical(dimnames(table(x))[[1L]], c("a", "b", "c"))
})

.factorFrame <- function(a, b, levelsA, levelsB = levelsA, orderedA = TRUE, orderedB = TRUE) {
    path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(data.frame(id = letters[seq_along(a)], a = a, b = b), path)
    DuckDBDataFrame(path, datacols = c("a", "b"), keycol = "id", collevels = list(
        a = list(levels = levelsA, ordered = orderedA),
        b = list(levels = levelsB, ordered = orderedB)))
}

test_that("pmax and pmin of ordered factors pick by level", {
    a <- c("low", "high", NA, "med")
    b <- c("med", "med", "low", "low")
    df <- .factorFrame(a, b, levels3)
    fa <- ordered(a, levels = levels3)
    fb <- ordered(b, levels = levels3)
    for (na.rm in c(FALSE, TRUE)) {
        expect_identical(.values(pmax(df[["a"]], df[["b"]], na.rm = na.rm)),
                         pmax(fa, fb, na.rm = na.rm), info = na.rm)
        expect_identical(.values(pmin(df[["a"]], df[["b"]], na.rm = na.rm)),
                         pmin(fa, fb, na.rm = na.rm), info = na.rm)
        expect_identical(.values(pmax(df[["a"]], "med", na.rm = na.rm)),
                         pmax(fa, "med", na.rm = na.rm), info = na.rm)
        expect_identical(.values(pmin(df[["a"]], "med", na.rm = na.rm)),
                         pmin(fa, "med", na.rm = na.rm), info = na.rm)
    }
    # the result is an ordered factor with the same levels
    expect_identical(levels(pmax(df[["a"]], df[["b"]])), levels3)
    expect_identical(.values(df[["b"]] < pmax(df[["a"]], df[["b"]])),
                     unname(fb < pmax(fa, fb)))

    # more than two arguments
    expect_identical(.values(pmax(df[["a"]], df[["b"]], "high")),
                     pmax(fa, fb, "high"))
    expect_identical(.values(pmin(df[["a"]], df[["b"]], "med", na.rm = TRUE)),
                     pmin(fa, fb, "med", na.rm = TRUE))

    # a label that is not a level is missing, with the warning R gives
    expect_warning(res <- pmax(df[["a"]], "zz", na.rm = TRUE), "invalid factor level")
    expect_identical(.values(res), suppressWarnings(pmax(fa, "zz", na.rm = TRUE)))
})

test_that("pmax and pmin of factors need the same levels, and an unordered factor has no order", {
    a <- c("low", "high", "med")
    b <- c("med", "med", "low")
    other <- .factorFrame(a, b, levels3, rev(levels3))
    expect_error(pmax(other[["a"]], other[["b"]]), "level sets of factors are different")

    mixed <- .factorFrame(a, b, levels3, levels3, TRUE, FALSE)
    expect_error(pmin(mixed[["a"]], mixed[["b"]]), "comparison of these types is not implemented")

    plain <- .factorFrame(c("a", "b", NA), c("b", "a", "a"), c("a", "b"), c("a", "b"), FALSE, FALSE)
    fa <- factor(c("a", "b", NA), levels = c("a", "b"))
    fb <- factor(c("b", "a", "a"), levels = c("a", "b"))
    expect_warning(res <- pmax(plain[["a"]], plain[["b"]]), "not meaningful for factors")
    expect_identical(.values(res), suppressWarnings(pmax(fa, fb)))
    expect_warning(res <- pmin(plain[["a"]], plain[["b"]], na.rm = TRUE), "not meaningful for factors")
    expect_identical(.values(res), suppressWarnings(pmin(fa, fb, na.rm = TRUE)))
})

test_that("pmax and pmin with a label that is not a level give NA, where base R returns the first argument", {
    a <- c("low", "high", NA, "med")
    df <- .factorFrame(a, c("med", "med", "low", "low"), levels3)
    fa <- ordered(a, levels = levels3)
    expect_warning(res <- pmax(df[["a"]], "zz"), "invalid factor level")
    expect_true(all(is.na(.values(res))))
    # base R returns the first argument unchanged, which is not what a label that
    # is not a level means
    expect_identical(suppressWarnings(pmax(fa, "zz")), fa)
})
