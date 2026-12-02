# rownames(x) <- NULL on a table with stored integer keys drops the labels and keeps
# the keys. The table then has no row names, which is what a metadata table of a
# Vector (the mcols of a GRangesList, which is where a SingleCellExperiment keeps its
# row data) has to have: S4Vectors strips the row names of what it is given, and
# GenomicRanges refuses a table that has them. Rows are still found by the keys.

skip_if_not_installed("arrow")

.unlabeled_fixture <- function() {
    f <- tempfile(fileext = ".parquet")
    arrow::write_parquet(data.frame(k = 1:4, v = c(10, 20, 30, 40), w = c("a", "b", "c", "d")), f)
    keys <- setNames(1:4, c("r1", "r2", "r3", "r4"))
    list(file = f, x = DuckDBDataFrame(f, datacols = c("v", "w"), keycol = list(k = keys)))
}

test_that("rownames<- NULL drops the labels, keeps the keys and the values", {
    t <- .unlabeled_fixture()
    on.exit(unlink(t$file))
    u <- t$x
    rownames(u) <- NULL
    expect_null(rownames(u))
    expect_identical(unname(DuckDBDataFrame:::.currentKeyValues(u)), 1:4)
    df <- as.data.frame(u)
    expect_identical(df$v, c(10, 20, 30, 40))
    expect_identical(df$w, c("a", "b", "c", "d"))
    expect_identical(rownames(df), as.character(1:4))   # automatic, as for any data frame
    expect_identical(attr(df, "row.names"), 1:4)
    expect_identical(dim(u), c(4L, 2L))
})

test_that("a table that was not unlabeled is as it was", {
    t <- .unlabeled_fixture()
    on.exit(unlink(t$file))
    expect_identical(rownames(t$x), c("r1", "r2", "r3", "r4"))
    expect_identical(rownames(as.data.frame(t$x)), c("r1", "r2", "r3", "r4"))
    # keys without names have always had the keys as row names
    f <- tempfile(fileext = ".parquet")
    on.exit(unlink(f), add = TRUE)
    arrow::write_parquet(data.frame(k = 1:3, v = c(1, 2, 3)), f)
    plain <- DuckDBDataFrame(f, datacols = "v", keycol = list(k = 1:3))
    expect_identical(rownames(plain), c("1", "2", "3"))
})

test_that("rows of an unlabeled table are found by their keys, in any order", {
    t <- .unlabeled_fixture()
    on.exit(unlink(t$file))
    u <- t$x
    rownames(u) <- NULL
    s <- u[c(3L, 1L), , drop = FALSE]
    expect_null(rownames(s))
    expect_identical(as.data.frame(s)$v, c(30, 10))
    expect_identical(as.data.frame(u[c(TRUE, FALSE, TRUE, FALSE), , drop = FALSE])$w, c("a", "c"))
    # a name is a key as a string
    expect_identical(as.data.frame(u["2", , drop = FALSE])$v, 20)
    expect_error(u["r2", , drop = FALSE], "invalid names")
    # a column that is added follows the keys
    u$z <- c(1.5, 2.5, 3.5, 4.5)
    expect_identical(as.data.frame(u)$z, c(1.5, 2.5, 3.5, 4.5))
    expect_null(rownames(u))
})

test_that("a column of an unlabeled table has no names, and a column of a labelled one has", {
    t <- .unlabeled_fixture()
    on.exit(unlink(t$file))
    u <- t$x
    rownames(u) <- NULL
    expect_null(names(as.vector(u$v)))
    expect_identical(as.vector(u$v), c(10, 20, 30, 40))
    expect_identical(names(as.vector(t$x$v)), c("r1", "r2", "r3", "r4"))
})

test_that("labels can be put back on an unlabeled table", {
    t <- .unlabeled_fixture()
    on.exit(unlink(t$file))
    u <- t$x
    rownames(u) <- NULL
    rownames(u) <- c("a", "b", "c", "d")
    expect_identical(rownames(u), c("a", "b", "c", "d"))
    expect_identical(rownames(as.data.frame(u)), c("a", "b", "c", "d"))
})

test_that("a table keyed by row number still refuses rownames<-", {
    f <- tempfile(fileext = ".parquet")
    on.exit(unlink(f))
    arrow::write_parquet(data.frame(v = 1:3), f)
    x <- DuckDBDataFrame(f)
    expect_error(rownames(x) <- NULL, "cannot replace row numbers")
})

test_that("an unlabeled table is accepted as the metadata columns of a Vector", {
    t <- .unlabeled_fixture()
    on.exit(unlink(t$file))
    sl <- S4Vectors::SimpleList(1, 2, 3, 4)
    S4Vectors::mcols(sl) <- t$x          # S4Vectors does rownames(x) <- NULL, as it does for any table
    expect_null(rownames(S4Vectors::mcols(sl)))
    expect_null(rownames(sl@elementMetadata))
    expect_identical(as.data.frame(S4Vectors::mcols(sl))$v, c(10, 20, 30, 40))
})

test_that("an unlabeled table prints", {
    t <- .unlabeled_fixture()
    on.exit(unlink(t$file))
    u <- t$x
    rownames(u) <- NULL
    expect_output(print(u), "DuckDBDataFrame with 4 rows and 2 columns")
})
