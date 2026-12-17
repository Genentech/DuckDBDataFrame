# A table with many identity columns: the query selects them under their own
# names without one expression each, and the result is what it was before.

.wide_file <- function(p, n = 20L) {
    cols <- setNames(lapply(seq_len(p), function(j) as.numeric(seq_len(n) + j)),
                     sprintf("g%d", seq_len(p)))
    d <- data.frame(id = sprintf("c%02d", seq_len(n)), cols, stringsAsFactors = FALSE)
    f <- tempfile(fileext = ".parquet")
    arrow::write_parquet(d, f)
    list(path = f, data = d)
}

test_that("a wide table collects exactly its data, in any column order", {
    f <- .wide_file(120L); on.exit(unlink(f$path), add = TRUE)
    x <- DuckDBDataFrame(f$path, keycol = "id")
    expected <- f$data
    rownames(expected) <- f$data$id
    expect_identical(as.data.frame(x), expected)
    j <- c(100L, 3L, 57L, 1L)
    expect_identical(as.data.frame(x[, j]), expected[, j])
    expect_identical(as.data.frame(x[c(5L, 2L), j]), expected[c(5L, 2L), j])
    expect_identical(names(x[, j]), names(expected)[j])
    expect_identical(ncol(x[, 0L]), 0L)
})

test_that("identity columns add no expression to the query, others still do", {
    f <- .wide_file(150L); on.exit(unlink(f$path), add = TRUE)
    x <- DuckDBDataFrame(f$path, keycol = "id")
    sql <- dbplyr::sql_render(DuckDBDataFrame:::tblconn(x))
    expect_lt(nchar(sql), 600L)
    x$s <- x$g1 + x$g2
    sql2 <- dbplyr::sql_render(DuckDBDataFrame:::tblconn(x))
    expect_match(sql2, "g1 \\+ g2")
    # one expression for the computed column, none for the 150 identities
    expect_lt(nchar(sql2), 1500L)
    expect_identical(as.data.frame(x)$s, f$data$g1 + f$data$g2)
    # a renamed column is not an identity and keeps its values
    y <- DuckDBDataFrame(f$path, keycol = "id")
    names(y)[2:3] <- c("first", "second")
    df <- as.data.frame(y)
    expect_identical(df$first, f$data$g1)
    expect_identical(df$second, f$data$g2)
    expect_identical(names(df)[4L], "g3")
    # swapped names are not identities either
    z <- DuckDBDataFrame(f$path, keycol = "id")
    names(z)[2:3] <- c("g2", "g1")
    dz <- as.data.frame(z)
    expect_identical(dz$g2, f$data$g1)
    expect_identical(dz$g1, f$data$g2)
})

test_that("awkward column names survive the select", {
    nm <- c("a b", "a.b", "a__b", "q'uote", "\u00e9", "select", "from", "A", "a")
    d <- data.frame(id = 1:5)
    for (k in seq_along(nm)) d[[nm[k]]] <- as.numeric(seq_len(5L) * k)
    f <- tempfile(fileext = ".parquet"); on.exit(unlink(f), add = TRUE)
    arrow::write_parquet(d, f)
    x <- DuckDBDataFrame(f, keycol = "id")
    expected <- d
    rownames(expected) <- NULL
    expect_identical(as.data.frame(x), expected)
    rv <- rev(seq_len(ncol(d)))
    expect_identical(as.data.frame(x[, rv]), expected[, rv])
    # a key that is also the name of a data column
    k2 <- DuckDBDataFrame(f, keycol = "id", datacols = c("id", "a b"))
    expect_identical(names(k2), c("id", "a b"))
    expect_identical(as.data.frame(k2)[["a b"]], d[["a b"]])
})
