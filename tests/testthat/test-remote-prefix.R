# A remote prefix is read through a listing of its Parquet files. DuckDB lists a
# local path with glob() too, so a local directory stands in for the prefix.

.remote_dir <- function(files = c("part-0.parquet", "part-1.parquet"), sidecars = TRUE) {
    dir <- tempfile()
    dir.create(dir)
    for (i in seq_along(files)) {
        arrow::write_parquet(data.frame(id = sprintf("r%d_%d", i, 1:2), x = c(i, 10 * i)),
                             file.path(dir, files[[i]]))
        if (sidecars) writeLines("{}", file.path(dir, paste0(files[[i]], ".json")))
    }
    dir
}

.as_remote <- function(env = parent.frame()) {
    testthat::local_mocked_bindings(.isRemotePath = function(x) TRUE,
                                    configureCloud = function(conn) invisible(NULL),
                                    .package = "DuckDBDataFrame", .env = env)
}

test_that("a remote prefix with sidecar files reads only its Parquet files", {
    dir <- .remote_dir()
    on.exit(unlink(dir, recursive = TRUE), add = TRUE)
    .as_remote()
    d <- DuckDBDataFrame(dir, datacols = "x", keycol = "id")
    expect_identical(nrow(d), 4L)
    expect_identical(sum(as.data.frame(d)$x), 33)
})

test_that("a remote prefix accepts every Parquet extension in any case", {
    dir <- .remote_dir(c("a.parquet", "b.PQ", "c.Parq"))
    on.exit(unlink(dir, recursive = TRUE), add = TRUE)
    .as_remote()
    expect_identical(nrow(DuckDBDataFrame(dir, datacols = "x", keycol = "id")), 6L)
})

test_that("a remote file whose name has glob characters is read literally", {
    dir <- .remote_dir(c("a[1].parquet", "b*.parquet", "c?.parquet"), sidecars = FALSE)
    on.exit(unlink(dir, recursive = TRUE), add = TRUE)
    .as_remote()
    expect_identical(nrow(DuckDBDataFrame(dir, datacols = "x", keycol = "id")), 6L)
})

test_that("a remote prefix without Parquet files is a classed error", {
    dir <- tempfile()
    dir.create(dir)
    on.exit(unlink(dir, recursive = TRUE), add = TRUE)
    writeLines("{}", file.path(dir, "meta.json"))
    .as_remote()
    expect_error(DuckDBDataFrame(dir), class = "duckdbdataframe_missing")
})

test_that("a remote prefix marked incomplete is refused", {
    dir <- .remote_dir()
    on.exit(unlink(dir, recursive = TRUE), add = TRUE)
    file.create(file.path(dir, "_INCOMPLETE"))
    .as_remote()
    expect_error(DuckDBDataFrame(dir), "marked incomplete")
})

test_that("a trailing slash on a remote prefix does not change what is read", {
    dir <- .remote_dir()
    on.exit(unlink(dir, recursive = TRUE), add = TRUE)
    .as_remote()
    expect_identical(nrow(DuckDBDataFrame(paste0(dir, "/"), datacols = "x", keycol = "id")), 4L)
})
