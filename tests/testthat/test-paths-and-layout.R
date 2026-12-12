# Where a resource is, and what is in the path to it, does not change what it holds.

.write_part <- function(dir, df, file = "part-0.parquet") {
    dir.create(dir, recursive = TRUE, showWarnings = FALSE)
    arrow::write_parquet(df, file.path(dir, file))
}

test_that("a key=value directory above a resource does not replace a column of it", {
    root <- tempfile("hive-")
    on.exit(unlink(root, recursive = TRUE))
    res <- file.path(root, "donor=zzz", "res")
    .write_part(res, data.frame(id = c("r1", "r2", "r3"), donor = c("a", "b", "c"), v = 1:3))

    expect_identical(as.data.frame(DuckDBDataFrame(res, keycol = "id"))$donor, c("a", "b", "c"))
    # a file that is named, and files that are named
    one <- file.path(res, "part-0.parquet")
    expect_identical(as.data.frame(DuckDBDataFrame(one, keycol = "id"))$donor, c("a", "b", "c"))
    .write_part(res, data.frame(id = c("r4", "r5"), donor = c("d", "e"), v = 4:5), "part-1.parquet")
    two <- file.path(res, c("part-0.parquet", "part-1.parquet"))
    expect_identical(as.data.frame(DuckDBDataFrame(two, keycol = "id"))$donor, letters[1:5])

    csv <- file.path(root, "donor=zzz", "t.csv")
    write.csv(data.frame(id = c("r1", "r2"), donor = c("a", "b")), csv, row.names = FALSE)
    expect_identical(as.data.frame(DuckDBDataFrame(csv, keycol = "id"))$donor, c("a", "b"))
})

test_that("directories inside a resource that are key=value are still partitions", {
    root <- tempfile("hive-")
    on.exit(unlink(root, recursive = TRUE))
    res <- file.path(root, "res")
    .write_part(file.path(res, "grp=1"), data.frame(id = c("r1", "r2"), v = 1:2))
    .write_part(file.path(res, "grp=2"), data.frame(id = c("r3", "r4"), v = 3:4))
    got <- as.data.frame(DuckDBDataFrame(res, keycol = "id"))
    expect_identical(sort(unique(got$grp)), 1:2)
    expect_identical(names(got), c("id", "v", "grp"))
    # one partition is still a partition
    one <- file.path(root, "one")
    .write_part(file.path(one, "grp=7"), data.frame(id = c("r1", "r2"), v = 1:2))
    expect_identical(unique(as.data.frame(DuckDBDataFrame(one, keycol = "id"))$grp), 7L)
    # files that are named, and are in different partitions, are partitions
    both <- file.path(res, c("grp=1", "grp=2"), "part-0.parquet")
    expect_identical(sort(as.data.frame(DuckDBDataFrame(both, keycol = "id"))$grp), c(1L, 1L, 2L, 2L))
})

test_that("a path with a name that is not ASCII can be read", {
    dir <- file.path(tempfile("utf8-"), "unié", "res")
    on.exit(unlink(dirname(dirname(dir)), recursive = TRUE))
    .write_part(dir, data.frame(id = c("a", "b"), v = 1:2))
    expect_identical(dim(DuckDBDataFrame(dir, keycol = "id")), c(2L, 2L))
    expect_identical(basename(parquetPartFiles(dir)), "part-0.parquet")
})

test_that("a directory with a backslash in its name can be read", {
    skip_on_os("windows")
    dir <- file.path(tempfile("bs-"), "back\\slash", "res")
    on.exit(unlink(dirname(dirname(dir)), recursive = TRUE))
    .write_part(dir, data.frame(id = c("a", "b"), v = 1:2))
    .write_part(dir, data.frame(id = c("c"), v = 3L), "part-1.parquet")
    expect_identical(as.data.frame(DuckDBDataFrame(dir, keycol = "id"))$v, 1:3)
})

test_that("the schemes that DuckDB reads remotely are remote", {
    for (s in c("s3", "s3a", "s3n", "gs", "gcs", "az", "azure", "abfss", "r2", "hf", "http", "https")) {
        expect_true(.isRemotePath(paste0(s, "://bucket/path")), info = s)
    }
    # DuckDB does not take the scheme in upper case for a remote one
    expect_false(.isRemotePath("S3://bucket/path"))
    expect_false(.isRemotePath("/local/path"))
    expect_false(.isRemotePath(c("s3://a", "s3://b")))
})

test_that("a remote prefix is not opened a second time by arrow", {
    dir <- tempfile()
    dir.create(dir)
    on.exit(unlink(dir, recursive = TRUE))
    arrow::write_parquet(data.frame(id = c("a", "b"), x = 1:2), file.path(dir, "part-0.parquet"))
    asked <- 0L
    testthat::local_mocked_bindings(
        open_dataset = function(...) { asked <<- asked + 1L; stop("arrow was asked") },
        .package = "DuckDBDataFrame")
    expect_identical(nrow(DuckDBDataFrame(dir, keycol = "id")), 2L)
    expect_identical(asked, 1L)       # a local path is, so the mock is in place

    testthat::local_mocked_bindings(.isRemotePath = function(x) TRUE,
                                    configureCloud = function(conn) invisible(NULL),
                                    .package = "DuckDBDataFrame")
    expect_identical(nrow(DuckDBDataFrame(dir, keycol = "id")), 2L)
    expect_identical(asked, 1L)
})

test_that("a resource that is partitioned for some of its files is left to DuckDB, which reports it", {
    root <- tempfile("hive-")
    on.exit(unlink(root, recursive = TRUE))
    res <- file.path(root, "res")
    .write_part(file.path(res, "grp=1"), data.frame(id = c("r1", "r2"), v = 1:2))
    .write_part(res, data.frame(id = "r3", v = 3L), "stray.parquet")
    err <- tryCatch(DuckDBDataFrame(res, keycol = "id"), error = identity)
    expect_s3_class(err, "duckdbdataframe_mixed_layout")
})
