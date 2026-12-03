## A table is a grid of its keys: 'nrow' is the number of key combinations, and a
## key combination names one row. Three things about that were not held:
## reading a table in which a combination repeats dropped rows without a word,
## subsetting the keys of an aggregated table gave the rows of the others too,
## and the setter of the dimension tables of a wrapper gave back the table that
## it wraps and not the wrapper.

.write_long <- function(d) {
    p <- tempfile(fileext = ".parquet")
    arrow::write_parquet(d, p)
    p
}

test_that("a table in which a key combination repeats is refused, not cut short", {
    long <- data.frame(r = rep(c("a", "b", "c"), each = 4L), c = rep(1:2, 6L), v = 1:12,
                       stringsAsFactors = FALSE)
    p <- .write_long(long)
    on.exit(unlink(p), add = TRUE)
    tb <- DuckDBTable(p, datacols = "v", keycols = list(r = c("a", "b", "c"), c = 1:2))
    expect_identical(nrow(tb), 6L)
    err <- tryCatch(as.data.frame(tb), error = function(e) e)
    expect_s3_class(err, "duckdbdataframe_duplicate_keys")
    expect_s3_class(err, "duckdbdataframe_error")
    expect_match(conditionMessage(err), "12 rows|more than 6")
    expect_match(conditionMessage(err), "r, c|keys")
})

test_that("a table with one row for each key combination, or fewer, reads every row", {
    full <- data.frame(r = rep(c("a", "b", "c"), each = 2L), c = rep(1:2, 3L), v = 1:6,
                       stringsAsFactors = FALSE)
    p <- .write_long(full)
    on.exit(unlink(p), add = TRUE)
    tb <- DuckDBTable(p, datacols = "v", keycols = list(r = c("a", "b", "c"), c = 1:2))
    expect_identical(nrow(as.data.frame(tb)), 6L)
    sparse <- full[-c(2L, 5L), ]
    p2 <- .write_long(sparse)
    on.exit(unlink(p2), add = TRUE)
    ts <- DuckDBTable(p2, datacols = "v", keycols = list(r = c("a", "b", "c"), c = 1:2))
    expect_identical(nrow(as.data.frame(ts)), 4L)
})

.nested <- function() {
    long <- data.frame(r = c("a", "a", "b", "c", "c", "c"), cc = c("x", "x", "y", "x", "y", "y"),
                       ord = c(1L, 2L, 1L, 1L, 1L, 2L), v = c(1.5, 2.5, 3, 4, 5, 6),
                       stringsAsFactors = FALSE)
    p <- .write_long(long)
    base <- DuckDBTable(p, datacols = "v", keycols = c("r", "cc"))
    agg <- dplyr::summarize(dplyr::group_by(base@conn, r, cc), v = sum(v, na.rm = TRUE),
                            .groups = "drop")
    list(path = p, table = DuckDBTable(agg, datacols = "v",
                                       keycols = list(r = c("a", "b", "c"), cc = c("x", "y"))))
}

test_that("subsetting the keys of an aggregated table keeps only those keys", {
    n <- .nested()
    on.exit(unlink(n$path), add = TRUE)
    sub <- n$table[list(r = "a", cc = c("x", "y")), ]
    df <- as.data.frame(sub)
    expect_identical(sort(unique(as.character(df$r))), "a")
    # the table is sparse: (a, y) has no row, so there is one row of two key combinations
    expect_identical(nrow(sub), 2L)
    expect_identical(nrow(df), 1L)
    expect_identical(df$v, 4)
    two <- as.data.frame(n$table[list(r = c("a", "c"), cc = "y"), ])
    expect_identical(sort(unique(as.character(two$r))), "c")
    expect_identical(two$v, 11)
    # the full table is unchanged
    expect_identical(nrow(as.data.frame(n$table)), 4L)
})

test_that("the filter on an aggregated table reaches the query, below the aggregate", {
    n <- .nested()
    on.exit(unlink(n$path), add = TRUE)
    sub <- n$table[list(r = "a", cc = c("x", "y")), ]
    sql <- as.character(dbplyr::sql_render(tblconn(sub)))
    expect_match(sql, "WHERE", fixed = TRUE)
    expect_false(grepl("HAVING", sql, fixed = TRUE))
})

test_that("the setter of the dimension tables gives back the object it was given", {
    p <- .write_long(data.frame(k = 1:4, a = c(1, 2, 3, 4), b = c(1L, 1L, 2L, 2L)))
    on.exit(unlink(p), add = TRUE)
    x <- DuckDBDataFrame(p, datacols = c("a", "b"), keycol = "k")
    col <- x[["a"]]
    col2 <- col
    dimtbls(col2) <- NULL
    expect_s4_class(col2, class(col))
    expect_identical(as.vector(col2), as.vector(col))
    t2 <- t(x)
    t3 <- t2
    dimtbls(t3) <- NULL
    expect_s4_class(t3, class(t2))
    x2 <- DuckDBDataFrame(p, datacols = c("a", "b"), keycol = "k")
    sp <- split(x2, x2[["b"]])
    expect_s4_class(sp, "DuckDBDataFrameList")
    sp2 <- sp
    dimtbls(sp2) <- NULL
    expect_s4_class(sp2, class(sp))
    expect_identical(names(sp2), names(sp))
})
