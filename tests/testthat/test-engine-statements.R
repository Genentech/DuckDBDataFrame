# What a positional subset, head(), rbind(), [[ and a key lookup send to DuckDB,
# and that the rows they return are the rows that they say they have.

.n_statements <- function(expr) {
    old <- options(.nstm = 0L)
    on.exit(options(old), add = TRUE)
    suppressMessages(trace("dbSendQuery", where = asNamespace("DBI"), print = FALSE,
                           tracer = quote(options(.nstm = getOption(".nstm") + 1L))))
    on.exit(suppressMessages(untrace("dbSendQuery", where = asNamespace("DBI"))), add = TRUE)
    force(expr)
    getOption(".nstm")
}

.engine_df <- function(n = 400L) {
    d <- data.frame(id = seq_len(n), a = (seq_len(n) * 7L) %% 100L, b = seq_len(n) / 10,
                    s = sprintf("k%04d", n + 1L - seq_len(n)), stringsAsFactors = FALSE)
    p <- tempfile(fileext = ".parquet")
    arrow::write_parquet(d, p)
    list(path = p, data = d)
}

test_that("a positional subset keeps the rows it names, and knows how many", {
    f <- .engine_df(); on.exit(unlink(f$path), add = TRUE)
    x <- DuckDBDataFrame(f$path)
    w <- x[x$a > 50L, ]
    ew <- f$data[f$data$a > 50L, ]
    expected <- function(d, pos) { r <- d[pos, , drop = FALSE]; rownames(r) <- as.character(pos); r }
    # one run of positions, runs that are few, runs that are many (an IN list),
    # none, and every position
    runs_many <- sort(c(seq(1L, 300L, 3L), 301L:302L))
    for (pos in list(1:10, -1L, 5:(nrow(x) - 1L), c(2L, 5L, 9L), integer(0), seq_len(nrow(x)),
                     runs_many)) {
        pos_x <- if (all(pos < 0L)) seq_len(nrow(x))[pos] else pos
        r <- x[pos, ]
        expect_identical(nrow(r), length(pos_x))
        df <- as.data.frame(r)
        expect_identical(nrow(df), length(pos_x))
        expect_identical(df, expected(f$data, pos_x))
    }
    # a table whose numbers are no longer 1..n: positions are ranks
    for (pos in list(1:10, -1L, c(2L, 5L, 9L), integer(0), seq(1L, nrow(w), 2L))) {
        pos_w <- if (all(pos < 0L)) seq_len(nrow(w))[pos] else pos
        r <- w[pos, ]
        expect_identical(nrow(r), length(pos_w))
        df <- as.data.frame(r)
        expect_identical(df, expected(ew, pos_w))
    }
    # more runs than the filter keeps as BETWEEN tests
    many <- DuckDBDataFrame(.engine_df(1500L)$path)
    pos <- seq(1L, 1500L, 2L)
    expect_identical(nrow(as.data.frame(many[pos, ])), length(pos))
    expect_identical(as.data.frame(many[pos, ])$id, pos)
})

test_that("a positional subset, head() and rbind() send no statement for a row count", {
    f <- .engine_df(); on.exit(unlink(f$path), add = TRUE)
    x <- DuckDBDataFrame(f$path)
    w <- x[x$a > 50L, ]
    # one execution of the summary of the table, and nothing to count afterwards
    expect_lte(.n_statements(w[1:10, ]), 1L)
    expect_lte(.n_statements(w[-1L, ]), 1L)
    expect_identical(.n_statements(head(w, 10L)), 0L)
    expect_identical(.n_statements(rbind(w, x)), 0L)
    # the counts that were not asked for are the counts that there are
    expect_identical(nrow(head(w, 10L)), 10L)
    expect_identical(nrow(head(w, 5000L)), nrow(w))
    expect_identical(nrow(head(w, 0L)), 0L)
    expect_identical(nrow(as.data.frame(head(w, 5000L))), nrow(w))
    expect_identical(nrow(rbind(w, x, head(x, 3L))), nrow(w) + nrow(x) + 3L)
    expect_identical(nrow(as.data.frame(rbind(w, x, head(x, 3L)))), nrow(w) + nrow(x) + 3L)
    # an empty table
    e <- x[x$a > 1000L, ]
    expect_identical(nrow(head(e, 3L)), 0L)
    expect_identical(nrow(rbind(e, e)), 0L)
    expect_identical(nrow(as.data.frame(rbind(e, x))), nrow(x))
})

test_that("a logical subset keeps the rows of a logical column and takes no other", {
    f <- .engine_df(); on.exit(unlink(f$path), add = TRUE)
    x <- DuckDBDataFrame(f$path)
    y <- x[x$a > 50L, ]
    expect_identical(nrow(as.data.frame(y)), sum(f$data$a > 50L))
    expect_error(x[x$a, ], "unsupported 'i'")
    expect_error(x[x$s, ], "unsupported 'i'")
})

test_that("[[ reads the types of all the columns once", {
    f <- .engine_df(); on.exit(unlink(f$path), add = TRUE)
    x <- DuckDBDataFrame(f$path)
    y <- x[x$a > 50L, ]
    y$d <- y$a * 2L
    y$e <- y$b + 1
    invisible(y[["id"]])
    # after the table is described, the other columns cost no statement
    expect_identical(.n_statements(for (j in colnames(y)) y[[j]]), 0L)
    expect_identical(unname(vapply(colnames(y), function(j) class(y[[j]]), "")),
                     rep("DuckDBColumn", 6L))
    expect_identical(unname(coltypes(y)), c("integer", "integer", "double", "character",
                                            "integer", "double"))
})

test_that("the schema of some columns of a described table is its types", {
    f <- .engine_df(); on.exit(unlink(f$path), add = TRUE)
    x <- DuckDBDataFrame(f$path)
    y <- x[x$a > 50L, ]
    whole <- DuckDBDataFrame:::.get_duckdb_schema(y@conn, y@datacols)
    expect_identical(names(whole), colnames(y))
    for (j in c("a", "s", "b")) {
        got <- DuckDBDataFrame:::.lookup_schema_cache(y@conn, y@datacols[j])
        expect_identical(got, whole[j])
        expect_identical(.n_statements(DuckDBDataFrame:::.get_duckdb_schema(y@conn, y@datacols[j])), 0L)
    }
    # a column that the entry does not have, or has as another expression, is
    # not answered from it
    other <- y@datacols["a"]
    other[[1L]] <- quote(b * 2)
    expect_null(DuckDBDataFrame:::.lookup_schema_cache(y@conn, other))
    expect_null(DuckDBDataFrame:::.lookup_schema_cache(y@conn, setNames(expression(zz), "zz")))
})

test_that("a vector added to a table with row numbers is aligned by the numbers it has", {
    f <- .engine_df(); on.exit(unlink(f$path), add = TRUE)
    x <- DuckDBDataFrame(f$path)
    keep <- c(3L, 5L, 9L, 20L, 21L, 100L)
    s <- x[keep, ]
    expect_identical(unname(DuckDBDataFrame:::.currentKeyValues(s)), bit64::as.integer64(keep))
    s$e <- seq_along(keep) * 10L
    df <- as.data.frame(s)
    expect_identical(df$e, seq_along(keep) * 10L)
    expect_identical(df$id, keep)
    w <- x[x$a > 50L, ]
    w$e <- seq_len(nrow(w))
    expect_identical(as.data.frame(w)$e, seq_len(nrow(w)))
})

test_that("labeled keys give the same names as the stored keys", {
    f <- .engine_df(); on.exit(unlink(f$path), add = TRUE)
    n <- nrow(f$data)
    lab <- sprintf("row%04d", rev(seq_len(n)))
    x <- DuckDBDataFrame(f$path, keycol = list(id = setNames(seq_len(n), lab)))
    df <- as.data.frame(x)
    expect_identical(rownames(df), lab[order(seq_len(n))][seq_len(n)][match(rownames(x), lab)])
    expect_identical(rownames(df), rownames(x))
    expect_identical(df$id, f$data$id[match(rownames(df), lab)])
    expect_identical(names(as.vector(x[["a"]])), rownames(x))
    sub <- x[lab[c(7L, 3L, 100L)], ]
    expect_identical(rownames(as.data.frame(sub)), rownames(sub))
    # a stored key set that is not the set that the table holds is not
    # reordered by position
    short <- DuckDBDataFrame(f$path, keycol = list(id = setNames(seq_len(n - 5L), lab[seq_len(n - 5L)])))
    expect_identical(DuckDBDataFrame:::.storedKeyOrder(c("a", "b"), c("b", "a")), 2:1)
    expect_null(DuckDBDataFrame:::.storedKeyOrder(c("a", "b", "c"), c("b", "a")))
    expect_null(DuckDBDataFrame:::.storedKeyOrder(c("a", "a"), c("a", "b")))
    expect_null(DuckDBDataFrame:::.storedKeyOrder(c("a", "b"), c("a", "a")))
    expect_null(DuckDBDataFrame:::.storedKeyOrder(c("a", "b"), c("a", NA)))
    expect_identical(DuckDBDataFrame:::.storedKeyOrder(character(), character()), integer())
})

test_that("a key set is registered once, whatever the order of its keys", {
    con <- acquireDuckDBConn()
    base_tbl <- dplyr::tbl(con, dplyr::sql("SELECT 1 AS x"))
    chr <- sprintf("k%04d", sample(400L))
    a <- DuckDBDataFrame:::.register_key_table(base_tbl, "k", chr)
    on.exit(try(duckdb::duckdb_unregister(con, dbplyr::remote_name(a)), silent = TRUE), add = TRUE)
    b <- DuckDBDataFrame:::.register_key_table(base_tbl, "k", rev(chr))
    expect_identical(dbplyr::remote_name(b), dbplyr::remote_name(a))
    expect_identical(.n_statements(DuckDBDataFrame:::.register_key_table(base_tbl, "k", chr)), 0L)
    expect_identical(nrow(dplyr::collect(b)), 400L)
})

test_that("a table opened from a path is not first looked up by name", {
    f <- .engine_df(); on.exit(unlink(f$path), add = TRUE)
    invisible(DuckDBDataFrame(f$path))
    # the description of the columns, and the count of the rows: no probe for a
    # table that is named by the path
    expect_lte(.n_statements(DuckDBDataFrame(f$path)), 2L)
    expect_error(DuckDBDataFrame(file.path(tempdir(), "no-such-file.parquet")),
                 "DuckDB could not open")
})

test_that("scattered positions are a join, not an IN list, and keep the rows in order", {
    f <- .engine_df(30000L); on.exit(unlink(f$path), add = TRUE)
    x <- DuckDBDataFrame(f$path)
    conn <- DuckDBDataFrame::acquireDuckDBConn()
    DBI::dbExecute(conn, "SET threads = 4")
    on.exit(DBI::dbExecute(conn, "SET threads = 1"), add = TRUE)
    expected <- function(d, pos) { r <- d[pos, , drop = FALSE]; rownames(r) <- as.character(pos); r }
    set.seed(11)
    # every position of a table numbered 1..n, and of one that is not
    pos <- sort(sample.int(nrow(x), 4000L))
    r <- x[pos, ]
    expect_identical(as.data.frame(r), expected(f$data, pos))
    sql <- as.character(dbplyr::sql_render(tblconn(r)))
    expect_lt(nchar(sql), 3000L)
    w <- x[x$a > 50L, ]
    ew <- f$data[f$data$a > 50L, ]
    pos_w <- sort(sample.int(nrow(w), 3000L))
    rw <- w[pos_w, ]
    expect_identical(as.data.frame(rw), expected(ew, pos_w))
    expect_lt(nchar(as.character(dbplyr::sql_render(tblconn(rw)))), 4000L)
    # the number of rows and a second subset of the result
    expect_identical(nrow(rw), length(pos_w))
    expect_identical(as.data.frame(r[c(1L, 10L, 4000L), ]), expected(f$data, pos[c(1L, 10L, 4000L)]))
})
