test_that("a local directory takes precedence over its file extension", {
    root <- tempfile()
    on.exit(unlink(root, recursive = TRUE))
    for (name in c("data.parquet", "data.pq", "data.parq", "data.csv.gz")) {
        path <- file.path(root, name)
        dir.create(path, recursive = TRUE)
        part <- file.path(path, "part-0.parquet")
        file.create(part)
        marker <- file.path(path, "_INCOMPLETE")
        file.create(marker)
        expect_error(parquetSource(path), "marked incomplete")
        unlink(marker)
        expect_match(parquetSource(path), "/**/", fixed = TRUE)
        expect_false(grepl("/**/", parquetSource(part), fixed = TRUE))
    }
})
