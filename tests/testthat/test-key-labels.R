# A table whose key is the integers 1 to n, with the names of the rows as their
# names, as the feature and sample tables of a package that was read are. Its row
# names are the labels and its key column holds the integers, so a vector that has
# a value for each row has to be joined to the integers. Joining it to the row
# names compared 'c1' with a UINT8 and stopped, for x$n <- 1:3 on a table that was
# read.

skip_if_not_installed("arrow")

.labelled <- function(labels = c("a", "b", "c"), v = c(10, 20, 30)) {
    f <- tempfile(fileext = ".parquet")
    arrow::write_parquet(data.frame(k = seq_along(labels), v = v), f)
    keys <- setNames(seq_along(labels), labels)
    list(file = f, x = DuckDBDataFrame(f, datacols = "v", keycol = list(k = keys)))
}

test_that("a table with labelled integer keys reports the labels and holds the integers", {
    t <- .labelled()
    on.exit(unlink(t$file))
    expect_identical(rownames(t$x), c("a", "b", "c"))
    expect_identical(unname(DuckDBDataFrame:::.currentKeyValues(t$x)), 1:3)
})

test_that("a column is added to a table with labelled keys, by $, [[ and [", {
    t <- .labelled()
    on.exit(unlink(t$file))
    x <- t$x
    x$n <- c(1.5, 2.5, 3.5)
    expect_identical(as.data.frame(x)$n, c(1.5, 2.5, 3.5))
    expect_identical(rownames(as.data.frame(x)), c("a", "b", "c"))
    x[["m"]] <- 4:6
    expect_identical(as.data.frame(x)$m, 4:6)
    x[, "p"] <- c("u", "v", "w")
    expect_identical(as.data.frame(x)$p, c("u", "v", "w"))
    # what was there is as it was
    expect_identical(as.data.frame(x)$v, c(10, 20, 30))
    expect_identical(unname(as.vector(x$n)), c(1.5, 2.5, 3.5))
})

test_that("a value for each row follows the order of the rows, after a subset that reorders them", {
    t <- .labelled()
    on.exit(unlink(t$file))
    y <- t$x[c("c", "a"), , drop = FALSE]
    expect_identical(rownames(y), c("c", "a"))
    y$n <- c(9, 8)
    df <- as.data.frame(y)
    expect_identical(rownames(df), c("c", "a"))
    expect_identical(df$v, c(30, 10))
    expect_identical(df$n, c(9, 8))
})

test_that("a factor, a scalar and a replacement are added to a table with labelled keys", {
    t <- .labelled()
    on.exit(unlink(t$file))
    x <- t$x
    x$f <- factor(c("lo", "hi", "lo"), levels = c("lo", "hi"))
    expect_identical(as.data.frame(x)$f, factor(c("lo", "hi", "lo"), levels = c("lo", "hi")))
    x$s <- 7
    expect_identical(as.data.frame(x)$s, c(7, 7, 7))
    x$v <- c(1, 2, 3)
    expect_identical(as.data.frame(x)$v, c(1, 2, 3))
    expect_error(x$z <- 1:2, "length")
})

test_that("a table with keys that have no labels, and one with string keys, still take a column", {
    f <- tempfile(fileext = ".parquet")
    on.exit(unlink(f))
    arrow::write_parquet(data.frame(k = 1:3, v = c(10, 20, 30)), f)
    x <- DuckDBDataFrame(f, datacols = "v", keycol = "k")
    x$n <- c(7, 8, 9)
    expect_identical(as.data.frame(x)$n, c(7, 8, 9))

    g <- tempfile(fileext = ".parquet")
    on.exit(unlink(g), add = TRUE)
    arrow::write_parquet(data.frame(k = c("p", "q", "r"), v = c(1, 2, 3)), g)
    y <- DuckDBDataFrame(g, datacols = "v", keycol = "k")
    y$n <- c(4, 5, 6)
    expect_identical(as.data.frame(y)$n, c(4, 5, 6))
    z <- y[c("r", "p"), , drop = FALSE]
    z$m <- c(1, 2)
    expect_identical(as.data.frame(z)$m, c(1, 2))
    expect_identical(as.data.frame(z)$v, c(3, 1))
})
