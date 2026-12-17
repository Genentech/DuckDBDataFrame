# duplicated() of a DuckDBColumn is answered from the collected values, and the
# column selection of a lazy table names its columns in the order given.
# The duplicated tests that fail on the earlier rank()-based method are the
# fromLast case on a numbered table and the integer64 and double cases; the
# others, and the column selection tests, pin behavior that did not change.

.dup_table <- function(v, keyed = FALSE) {
    d <- data.frame(v = v, k = seq_along(v))
    path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(d, path)
    if (keyed) DuckDBDataFrame(path, keycol = "k") else DuckDBDataFrame(path)
}

test_that("duplicated of a DuckDBColumn matches base R for atomic types", {
    chr <- c("a", "b", "a", NA, "", "", NA, "c", "b")
    int <- c(1L, 2L, 1L, NA, 3L, 3L, NA, 5L, 2L)
    lgl <- c(TRUE, FALSE, NA, TRUE, NA, FALSE, TRUE)
    for (keyed in c(FALSE, TRUE)) {
        for (v in list(chr, int, lgl, rep("x", 5), letters[1:5], "q")) {
            x <- .dup_table(v, keyed)$v
            expect_identical(duplicated(x), duplicated(v))
            expect_identical(unname(duplicated(x)), duplicated(v))
        }
    }
    x <- .dup_table(chr, TRUE)$v
    expect_identical(duplicated(x, fromLast = TRUE), duplicated(chr, fromLast = TRUE))
})

test_that("duplicated of a double column keeps NaN and NA as one value, and -0 equal to 0", {
    v <- c(1, NaN, NA, NaN, NA, Inf, -Inf, Inf, 0, -0, 1)
    expected <- c(FALSE, FALSE, TRUE, TRUE, TRUE, FALSE, FALSE, TRUE, FALSE, TRUE, TRUE)
    for (keyed in c(FALSE, TRUE)) {
        x <- .dup_table(v, keyed)$v
        expect_identical(duplicated(x), expected)
    }
    x <- .dup_table(v, TRUE)$v
    v2 <- v
    v2[is.nan(v2)] <- NA
    expect_identical(duplicated(x, fromLast = TRUE), duplicated(v2, fromLast = TRUE))
})

test_that("duplicated of integer64 and factor columns follows the values", {
    i64 <- bit64::as.integer64(c(1, 2, 1, NA, 2^40, 2^40, 3))
    x <- .dup_table(i64, TRUE)$v
    expect_identical(duplicated(x), c(FALSE, FALSE, TRUE, FALSE, FALSE, TRUE, FALSE))
    fac <- factor(c("u", "v", "u", NA, "w", "v"))
    x <- .dup_table(fac, TRUE)$v
    expect_identical(duplicated(x), duplicated(as.vector(x)))
})

test_that("duplicated of a column after a filter, a subset, or with no rows", {
    v <- c("a", "b", "a", "c", "a")
    tbl <- .dup_table(v, TRUE)
    expect_identical(duplicated(tbl[2:5, ]$v), duplicated(v[2:5]))
    expect_identical(duplicated(tbl[c(5, 1, 3), ]$v), duplicated(v[c(5, 1, 3)]))
    expect_identical(duplicated(tbl[integer(0), ]$v), logical(0))
    expect_identical(duplicated(.dup_table("only")$v), FALSE)
})

test_that("duplicated of a column keeps the argument checks of the Vector method", {
    x <- .dup_table(c("a", "a"), TRUE)$v
    expect_error(duplicated(x, incomparables = NA), "only accepts 'incomparables=FALSE'")
    expect_error(duplicated(x, fromLast = NA), "'fromLast' must be TRUE or FALSE")
    expect_identical(duplicated(x, incomparables = FALSE), c(FALSE, TRUE))
})

test_that("duplicated(fromLast = TRUE) works on a numbered table", {
    v <- c("a", "b", "a", "c", "b")
    x <- .dup_table(v)$v
    expect_identical(duplicated(x, fromLast = TRUE), duplicated(v, fromLast = TRUE))
})

test_that("column selection keeps the order and the odd names of a table", {
    nms <- c("a b", "a.b", "a__b", "x'y", "x\"y", "caf\u00e9", "\u65e5\u672c",
             "select", "from", "order", "NULL", "1abc", "a;b", "%s", "{x}", "A")
    d <- as.data.frame(setNames(lapply(seq_along(nms), function(i) as.numeric(i) * 1:3), nms),
                       check.names = FALSE)
    d$k <- 1:3
    path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(d, path)
    for (keycol in list(NULL, "k")) {
        x <- if (is.null(keycol)) DuckDBDataFrame(path) else DuckDBDataFrame(path, keycol = keycol)
        got <- as.data.frame(x)
        expect_identical(colnames(got)[seq_along(nms)], nms)
        expect_equal(unname(as.list(got[nms])), unname(as.list(d[nms])), ignore_attr = TRUE)
        pick <- c(5L, 2L, 9L, 1L, 16L)
        y <- x[, pick]
        expect_identical(colnames(y), nms[pick])
        expect_identical(colnames(as.data.frame(y)), nms[pick])
    }
})

test_that("the select of a table with many columns lists each column once, in order", {
    p <- 400L
    d <- as.data.frame(matrix(seq_len(3L * p), 3L))
    colnames(d) <- sprintf("c%03d", rev(seq_len(p)))
    d$k <- 1:3
    path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(d, path)
    x <- DuckDBDataFrame(path, keycol = "k")
    expect_identical(colnames(tblconn(x))[seq_len(p)], colnames(d)[seq_len(p)])
    expect_identical(colnames(as.data.frame(x))[seq_len(p)], colnames(d)[seq_len(p)])
    sql <- as.character(dbplyr::sql_render(tblconn(x)))
    select_list <- sub("\nFROM.*$", "", sql)
    # each column is listed once, or the list is a star (nothing to rename)
    listed <- lengths(regmatches(select_list, gregexpr("c[0-9]{3}", select_list)))
    expect_true(identical(listed, p) || (listed == 0L && grepl("*", select_list, fixed = TRUE)))
})
