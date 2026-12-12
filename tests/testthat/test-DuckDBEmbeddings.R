# Tests the basic functions of a DuckDBEmbeddings.
# library(testthat); library(DuckDBDataFrame); source("setup.R"); source("test-DuckDBEmbeddings.R")

test_that("DuckDBEmbeddings is created from ARRAY[DOUBLE] columns (no keycol)", {
    object <- DuckDBDataFrame(embeddings_parquet)[["pca"]]
    expected <- do.call(rbind, embeddings_df[["pca"]])

    expect_true(validObject(object))
    expect_s4_class(object, "DuckDBEmbeddings")
    expect_true(length(capture.output(show(object))) > 0L)
    expect_identical(dbconn(object), acquireDuckDBConn())
    expect_s3_class(tblconn(object), "tbl_duckdb_connection")
    expect_identical(dim(object), dim(expected))
    expect_identical(nrow(object), nrow(expected))
    expect_identical(ncol(object), ncol(expected))
})

test_that("DuckDBEmbeddings is created from ARRAY[DOUBLE] columns (keycol name)", {
    object <- DuckDBDataFrame(embeddings_parquet, keycol = "cell_id")[["pca"]]
    expected <- do.call(rbind, embeddings_df[["pca"]])

    expect_true(validObject(object))
    expect_s4_class(object, "DuckDBEmbeddings")
    expect_true(length(capture.output(show(object))) > 0L)
    expect_identical(dbconn(object), acquireDuckDBConn())
    expect_s3_class(tblconn(object), "tbl_duckdb_connection")
    expect_identical(dim(object), dim(expected))
    expect_identical(nrow(object), nrow(expected))
    expect_identical(ncol(object), ncol(expected))
})

test_that("DuckDBEmbeddings is created from ARRAY[DOUBLE] columns (keycol list)", {
    cell_ids <- embeddings_df[["cell_id"]]
    object <- DuckDBDataFrame(embeddings_parquet, keycol = list(cell_id = cell_ids))[["pca"]]
    expected <- do.call(rbind, embeddings_df[["pca"]])
    rownames(expected) <- cell_ids
    checkDuckDBEmbeddings(object, expected)
})

test_that("DuckDBEmbeddings works with different embedding dimensions", {
    cell_ids <- embeddings_df[["cell_id"]]
    object <- DuckDBDataFrame(embeddings_parquet, keycol = list(cell_id = cell_ids))[["pca"]]
    expected <- do.call(rbind, embeddings_df[["pca"]])
    rownames(expected) <- cell_ids
    checkDuckDBEmbeddings(object, expected)

    cell_ids <- embeddings_df[["cell_id"]]
    object <- DuckDBDataFrame(embeddings_parquet, keycol = list(cell_id = cell_ids))[["umap"]]
    expected <- do.call(rbind, embeddings_df[["umap"]])
    rownames(expected) <- cell_ids
    checkDuckDBEmbeddings(object, expected)

    cell_ids <- embeddings_df[["cell_id"]]
    object <- DuckDBDataFrame(embeddings_parquet, keycol = list(cell_id = cell_ids))[["tsne"]]
    expected <- do.call(rbind, embeddings_df[["tsne"]])
    rownames(expected) <- cell_ids
    checkDuckDBEmbeddings(object, expected)
})

test_that("head works for DuckDBEmbeddings", {
    cell_ids <- embeddings_df[["cell_id"]]
    object <- DuckDBDataFrame(embeddings_parquet, keycol = list(cell_id = cell_ids))[["pca"]]
    expected <- do.call(rbind, embeddings_df[["pca"]])
    rownames(expected) <- cell_ids

    checkDuckDBEmbeddings(head(object, 10), head(expected, 10))
})

test_that("tail works for DuckDBEmbeddings", {
    cell_ids <- embeddings_df[["cell_id"]]
    object <- DuckDBDataFrame(embeddings_parquet, keycol = list(cell_id = cell_ids))[["pca"]]
    expected <- do.call(rbind, embeddings_df[["pca"]])
    rownames(expected) <- cell_ids

    checkDuckDBEmbeddings(tail(object, 10), tail(expected, 10))
})

test_that("extractROWS works for DuckDBEmbeddings", {
    cell_ids <- embeddings_df[["cell_id"]]
    object <- DuckDBDataFrame(embeddings_parquet, keycol = list(cell_id = cell_ids))[["pca"]]
    expected <- do.call(rbind, embeddings_df[["pca"]])
    rownames(expected) <- cell_ids

    checkDuckDBEmbeddings(object[1:10, ], expected[1:10, ])
    checkDuckDBEmbeddings(object[c("cell_001", "cell_050", "cell_100"), ],
                          expected[c("cell_001", "cell_050", "cell_100"), ])
})

test_that("extractCOLS works for DuckDBEmbeddings", {
    cell_ids <- embeddings_df[["cell_id"]]
    object <- DuckDBDataFrame(embeddings_parquet, keycol = list(cell_id = cell_ids))[["pca"]]
    expected <- do.call(rbind, embeddings_df[["pca"]])
    rownames(expected) <- cell_ids

    checkDuckDBEmbeddings(object[, 1:10], expected[, 1:10])
    checkDuckDBColumn(object[, 1], expected[, 1])
})

test_that("2D subsetting works for DuckDBEmbeddings", {
    cell_ids <- embeddings_df[["cell_id"]]
    object <- DuckDBDataFrame(embeddings_parquet, keycol = list(cell_id = cell_ids))[["pca"]]
    expected <- do.call(rbind, embeddings_df[["pca"]])
    rownames(expected) <- cell_ids

    checkDuckDBEmbeddings(object[1:10, ], expected[1:10, ])
    checkDuckDBEmbeddings(object[, 1:5], expected[, 1:5])
    checkDuckDBEmbeddings(object[1:10, 1:5], expected[1:10, 1:5])
})

test_that("show method works for DuckDBEmbeddings", {
    cell_ids <- embeddings_df[["cell_id"]]
    object <- DuckDBDataFrame(embeddings_parquet, keycol = list(cell_id = cell_ids))[["pca"]]

    output <- capture.output(show(object))
    expect_true(length(output) > 0L)
    expect_true(any(grepl("DuckDBEmbeddings", output)))
    expect_true(any(grepl("100 x 50", output)))
})

test_that("as.list works for DuckDBEmbeddings", {
    cell_ids <- embeddings_df[["cell_id"]]
    object <- DuckDBDataFrame(embeddings_parquet, keycol = list(cell_id = cell_ids))[["pca"]]
    expected <- lapply(embeddings_df[["pca"]], identity)
    names(expected) <- cell_ids

    expect_equal(as.list(object), expected, check.attributes = FALSE)
})

test_that("elementNROWS works for DuckDBEmbeddings", {
    cell_ids <- embeddings_df[["cell_id"]]
    object <- DuckDBDataFrame(embeddings_parquet, keycol = list(cell_id = cell_ids))[["pca"]]
    expected <- do.call(rbind, embeddings_df[["pca"]])
    rownames(expected) <- cell_ids

    elem_nrows <- elementNROWS(object)
    expect_identical(length(elem_nrows), 100L)
    expect_true(all(elem_nrows == 50L))
})

test_that("getListElement works for DuckDBEmbeddings", {
    cell_ids <- embeddings_df[["cell_id"]]
    object <- DuckDBDataFrame(embeddings_parquet, keycol = list(cell_id = cell_ids))[["pca"]]
    expected <- do.call(rbind, embeddings_df[["pca"]])

    expect_equal(object[[1]], expected[1, , drop = FALSE], tolerance = 1e-10)
})

test_that("as.matrix strips aliased-keycol names from matrix dimnames", {
    # An aliased keycol (db codes -> display-name aliases) makes
    # .map_keycol_names() return a NAMED character vector; rownames<- keeps that
    # inner names attribute (unlike names<-), which used to leave stray names on
    # the matrix's dimnames[[1]] and break equality with a plain-rownames matrix.
    tf <- tempfile(fileext = ".parquet")
    on.exit(unlink(tf), add = TRUE)
    n <- 5L
    mat <- matrix(rnorm(n * 4), n, 4)
    df <- data.frame(code = seq_len(n), pca = I(asplit(mat, 1L)))
    arrow::write_parquet(df, tf)

    kc <- list(code = setNames(seq_len(n), sprintf("cell%02d", seq_len(n))))
    emb <- DuckDBDataFrame(tf, keycol = kc)[["pca"]]
    expect_false(is.null(names(emb@table@keycols[[1L]])))   # keycol is aliased

    m <- as.matrix(emb)
    expect_identical(rownames(m), sprintf("cell%02d", seq_len(n)))
    expect_null(names(rownames(m)))          # no stray inner names
    expect_null(names(dimnames(m)[[1L]]))
})

test_that("as.matrix() of embeddings follows the order of the object, not of the file", {
    # SQL returned the rows in the order of the file, so head(), x[i, ] and
    # as.list() gave the right rows in the wrong order
    set.seed(3)
    n <- 8L
    ids <- sprintf("cell_%02d", sample(n))              # a shuffled file
    truth <- matrix(round(rnorm(n * 3), 3), n, 3, dimnames = list(ids, NULL))
    d <- data.frame(cell_id = ids, pca = I(asplit(unname(truth), 1L)),
                    stringsAsFactors = FALSE)
    path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(d, path)
    on.exit(unlink(path))

    keycols <- list(derived = "cell_id",
                    user = list(cell_id = rev(sort(ids))))
    for (nm in names(keycols)) {
        emb <- DuckDBDataFrame(path, keycol = keycols[[nm]])[["pca"]]
        own <- rownames(emb)
        m <- as.matrix(emb)
        expect_identical(rownames(m), own, info = nm)
        expect_equal(m, truth[own, ], info = nm)
        expect_identical(rownames(as.matrix(head(emb, 3L))), head(own, 3L), info = nm)
        expect_identical(rownames(as.matrix(emb[2:4, ])), own[2:4], info = nm)
        expect_identical(names(as.list(emb)), own, info = nm)
    }
})

test_that("an embedding with no dimensions is read, as an n x 0 matrix", {
    # a column of empty lists: DuckDB has no array of size 0, so it cannot be cast
    # to a fixed-size array as every other embedding is
    ids <- c("a", "b", "c", "d")
    d <- data.frame(cell_id = ids, zero = I(rep(list(numeric()), 4L)),
                    pca = I(asplit(matrix(as.numeric(1:8), 4L, 2L), 1L)))
    path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(d, path)
    on.exit(unlink(path))

    frame <- DuckDBDataFrame(path, keycol = "cell_id")
    emb <- frame[["zero"]]
    expect_s4_class(emb, "DuckDBEmbeddings")
    expect_true(validObject(emb))
    expect_identical(dim(emb), c(4L, 0L))
    m <- as.matrix(emb)
    expect_identical(dim(m), c(4L, 0L))
    expect_identical(rownames(m), ids)
    expect_true(is.numeric(m))
    expect_length(capture.output(show(emb)), 1L)

    # rows can be selected, and the neighbouring embedding is untouched
    expect_identical(dim(as.matrix(emb[c(2L, 4L), ])), c(2L, 0L))
    expect_identical(dim(as.matrix(frame[c("b", "d"), ][["zero"]])), c(2L, 0L))
    expect_equal(unname(as.matrix(frame[["pca"]])), matrix(as.numeric(1:8), 4L, 2L))

    # a list column that is not all empty is not an embedding
    ragged <- data.frame(cell_id = ids, v = I(list(numeric(), 1, c(1, 2), numeric())))
    path2 <- tempfile(fileext = ".parquet")
    arrow::write_parquet(ragged, path2)
    on.exit(unlink(path2), add = TRUE)
    expect_false(is(DuckDBDataFrame(path2, keycol = "cell_id")[["v"]], "DuckDBEmbeddings"))
})

test_that("no columns can be selected from an embedding", {
    object <- DuckDBDataFrame(embeddings_parquet, keycol = "cell_id")[["pca"]]
    none <- object[, integer(0)]
    expect_s4_class(none, "DuckDBEmbeddings")
    expect_identical(dim(none), c(nrow(object), 0L))
    expect_identical(dim(as.matrix(none)), c(nrow(object), 0L))
    expect_identical(rownames(as.matrix(none)), rownames(as.matrix(object)))
})
