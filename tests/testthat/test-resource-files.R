# Which files a directory is read from. These tests pin what the reader does with
# a resource directory, so that the rule for the files of a resource can be
# changed in one place and a change of behaviour is a change of a test. The
# blocks marked "rule" say what the rule is and are the ones that a change of
# the rule edits.

skip_if_not_installed("arrow")

test_that("a directory is read from all of its parts", {
    dir <- .mk_resource(3L, rows_per_part = 4L)
    on.exit(unlink(dir, recursive = TRUE))
    expect_identical(.nrow_read(dir), 12L)
    expect_setequal(as.data.frame(DuckDBDataFrame(dir))$v, 1:12)
})

test_that("a hive-partitioned directory is read, and its partition column is a column", {
    dir <- .mk_resource(3L, hive = TRUE, rows_per_part = 2L)
    on.exit(unlink(dir, recursive = TRUE))
    x <- as.data.frame(DuckDBDataFrame(dir))
    expect_identical(nrow(x), 6L)
    expect_true("g" %in% names(x))
    expect_setequal(x$g, 1:3)
})

test_that("a part in a subdirectory of a plain directory is read", {
    dir <- .mk_resource(2L)
    on.exit(unlink(dir, recursive = TRUE))
    .write_part(dir, file.path("sub", "x.parquet"))
    expect_identical(.nrow_read(dir), 7L)
})

test_that("a part with a name that starts with _ or . is read when the directory has other parts", {
    dir <- .mk_resource(2L)
    on.exit(unlink(dir, recursive = TRUE))
    .write_part(dir, "_x.parquet", v = 100L)
    expect_identical(.nrow_read(dir), 7L)
    .write_part(dir, ".h.parquet", v = 101L)
    expect_identical(.nrow_read(dir), 8L)
    .write_part(dir, file.path(".dot", "p.parquet"), v = 102L)
    .write_part(dir, file.path("_dir", "p.parquet"), v = 103L)
    expect_identical(.nrow_read(dir), 10L)
})

test_that("a copy of a part is read as more rows, and nothing says so", {
    dir <- .mk_resource(2L)
    on.exit(unlink(dir, recursive = TRUE))
    .damage(dir, "stray_copy")
    expect_identical(.nrow_read(dir), 9L)
})

test_that("a missing part gives fewer rows, and nothing says so", {
    dir <- .mk_resource(3L, hive = TRUE)
    on.exit(unlink(dir, recursive = TRUE))
    .damage(dir, "delete_hive_dir")
    expect_identical(.nrow_read(dir), 6L)
})

test_that("files that are not parts are not read", {
    dir <- .mk_resource(2L)
    on.exit(unlink(dir, recursive = TRUE))
    writeLines("notes", file.path(dir, "README.txt"))
    writeLines("x", file.path(dir, ".DS_Store"))
    file.create(file.path(dir, "_SUCCESS"))
    expect_identical(.nrow_read(dir), 6L)
})

test_that("a directory with a _INCOMPLETE marker at its top is refused, and one with the marker below it is not", {
    dir <- .mk_resource(2L)
    on.exit(unlink(dir, recursive = TRUE))
    file.create(file.path(dir, "_INCOMPLETE"))
    expect_error(DuckDBDataFrame(dir), "marked incomplete")
    unlink(file.path(dir, "_INCOMPLETE"))
    dir.create(file.path(dir, "sub"))
    file.create(file.path(dir, "sub", "_INCOMPLETE"))
    expect_identical(.nrow_read(dir), 6L)
})

test_that("the parts that a read uses are the files that list.files finds, hidden names included", {
    dir <- .mk_resource(2L)
    on.exit(unlink(dir, recursive = TRUE))
    .write_part(dir, "_x.parquet")
    .write_part(dir, ".h.parquet")
    .write_part(dir, file.path("sub", "x.parquet"))
    .write_part(dir, file.path(".dot", "p.parquet"))
    listed <- list.files(dir, "[.]parquet$", recursive = TRUE, all.files = TRUE,
                         full.names = TRUE)
    conn <- acquireDuckDBConn()
    globbed <- DBI::dbGetQuery(conn, sprintf("SELECT file FROM glob('%s/**/*.parquet')",
                                             gsub("'", "''", dir)))$file
    expect_setequal(normalizePath(listed), normalizePath(globbed))
    # and the reader reads one row of each of them
    expect_identical(.nrow_read(dir), length(listed) + 4L)
})

test_that("a vector of files is read as one table, and a vector that mixes formats is an error", {
    dir <- .mk_resource(2L)
    on.exit(unlink(dir, recursive = TRUE))
    files <- file.path(dir, c("part-0.parquet", "part-1.parquet"))
    expect_identical(nrow(as.data.frame(DuckDBDataFrame(files))), 6L)
    csv <- tempfile(fileext = ".csv")
    on.exit(unlink(csv), add = TRUE)
    write.csv(data.frame(v = 1L), csv, row.names = FALSE)
    expect_error(DuckDBDataFrame(c(files[1L], csv)))
})

test_that("a single file is read whatever its case, and csv and tsv files too", {
    pq <- tempfile(fileext = ".pq")
    PQ <- tempfile(fileext = ".PARQUET")
    tsv <- tempfile(fileext = ".tsv")
    on.exit(unlink(c(pq, PQ, tsv)))
    arrow::write_parquet(data.frame(v = 1:2), pq)
    arrow::write_parquet(data.frame(v = 1:3), PQ)
    write.table(data.frame(v = 1:4), tsv, sep = "\t", row.names = FALSE)
    expect_identical(nrow(as.data.frame(DuckDBDataFrame(pq))), 2L)
    expect_identical(nrow(as.data.frame(DuckDBDataFrame(PQ))), 3L)
    expect_identical(nrow(as.data.frame(DuckDBDataFrame(tsv))), 4L)
})

test_that("a part that is not Parquet, in a directory, is an error that names the directory", {
    dir <- .mk_resource(2L)
    on.exit(unlink(dir, recursive = TRUE))
    .damage(dir, "appledouble")
    err <- tryCatch(DuckDBDataFrame(dir), error = function(e) e)
    expect_s3_class(err, "duckdbdataframe_error")
    expect_match(conditionMessage(err), basename(dir), fixed = TRUE)
})

# rule: the parts of a directory are the files with a Parquet extension, in any
# case, hidden names included
test_that("rule: a directory that holds only a part with a hidden name is read from it", {
    dir <- tempfile("resource")
    dir.create(dir)
    on.exit(unlink(dir, recursive = TRUE))
    .write_part(dir, ".only.parquet", v = 7L)
    expect_identical(as.data.frame(DuckDBDataFrame(dir))$v, 7L)
})

test_that("rule: .parquet, .pq and .parq parts, in any case, are parts of a directory", {
    for (name in c("a.parquet", "a.pq", "a.parq", "a.PARQUET", "a.PQ", "a.Parq", "a.PaRqUeT")) {
        dir <- tempfile("resource")
        dir.create(dir)
        .write_part(dir, name, v = 5L)
        expect_identical(as.data.frame(DuckDBDataFrame(dir))$v, 5L, info = name)
        expect_identical(length(parquetPartFiles(dir)), 1L, info = name)
        unlink(dir, recursive = TRUE)
    }
})

test_that("rule: a directory of parts with several extensions is read from all of them", {
    dir <- tempfile("resource")
    dir.create(dir)
    on.exit(unlink(dir, recursive = TRUE))
    .write_part(dir, "a.parquet", v = 1L)
    .write_part(dir, "b.pq", v = 2L)
    .write_part(dir, "c.PARQ", v = 3L)
    .write_part(dir, file.path("sub", "d.Pq"), v = 4L)
    .write_part(dir, ".e.PARQUET", v = 5L)
    expect_setequal(as.data.frame(DuckDBDataFrame(dir))$v, 1:5)
    expect_identical(length(parquetPartFiles(dir)), 5L)
})

test_that("rule: a file whose name only looks like a Parquet extension is not a part", {
    dir <- .mk_resource(1L)
    on.exit(unlink(dir, recursive = TRUE))
    for (name in c("x.parquet.bak", "x.pqx", "x.parquet.gz", "xpq", "x.parque", "pq.txt")) {
        writeLines("not a part", file.path(dir, name))
    }
    expect_identical(length(parquetPartFiles(dir)), 1L)
    expect_identical(.nrow_read(dir), 3L)
})

test_that("rule: a directory with no part, whatever else it holds, has no Parquet files", {
    dir <- tempfile("resource")
    dir.create(dir)
    on.exit(unlink(dir, recursive = TRUE))
    writeLines("x", file.path(dir, "part-0.parquet.bak"))
    err <- tryCatch(DuckDBDataFrame(dir), error = function(e) e)
    expect_s3_class(err, "duckdbdataframe_missing")
    expect_match(conditionMessage(err), "has no Parquet files")
})

test_that("parquetPartFiles lists the parts that a read uses, sorted in the C locale", {
    dir <- .mk_resource(3L)
    on.exit(unlink(dir, recursive = TRUE))
    .write_part(dir, "_x.parquet")
    .write_part(dir, ".h.parquet")
    .write_part(dir, file.path(".dot", "p.parquet"))
    writeLines("x", file.path(dir, ".DS_Store"))
    file.create(file.path(dir, "_SUCCESS"))
    arrow::write_parquet(data.frame(v = 1L), file.path(dir, "part-9.pq"))
    writeLines("x", file.path(dir, "notes.parquet.bak"))
    files <- parquetPartFiles(dir)
    expect_length(files, 7L)
    expect_true(all(grepl("[.](parquet|pq)$", files)))
    expect_identical(files, sort(files, method = "radix"))
    expect_identical(.nrow_read(dir), 9L + 3L + 1L)
    # the part files are the ones that DuckDB's own glob finds
    conn <- acquireDuckDBConn()
    globs <- DuckDBDataFrame:::.partGlob(dir, files)
    globbed <- DBI::dbGetQuery(conn, sprintf("SELECT file FROM glob([%s])",
                                             paste(sprintf("'%s'", gsub("'", "''", globs)), collapse = ", ")))$file
    expect_setequal(normalizePath(files), normalizePath(globbed))
})

test_that("parquetPartFiles of a file is the file, of a directory with none is empty, of nothing is empty", {
    f <- tempfile(fileext = ".parquet")
    on.exit(unlink(f))
    arrow::write_parquet(data.frame(v = 1L), f)
    expect_identical(parquetPartFiles(f), f)
    empty <- tempfile()
    dir.create(empty)
    on.exit(unlink(empty, recursive = TRUE), add = TRUE)
    expect_identical(parquetPartFiles(empty), character())
    expect_identical(parquetPartFiles(file.path(empty, "nope")), character())
    expect_error(parquetPartFiles(c("a", "b")), "single string")
    expect_error(parquetPartFiles(NA_character_), "single string")
})

test_that("a directory with a name that has glob characters is read from its own parts", {
    base <- tempfile()
    dir <- file.path(base, "br[1]ck")
    dir.create(dir, recursive = TRUE)
    on.exit(unlink(base, recursive = TRUE))
    arrow::write_parquet(data.frame(v = 1:2), file.path(dir, "part-0.parquet"))
    other <- file.path(base, "bring")
    dir.create(other)
    arrow::write_parquet(data.frame(v = 99L), file.path(other, "part-0.parquet"))
    expect_identical(sort(as.data.frame(DuckDBDataFrame(dir))$v), 1:2)
    expect_identical(length(parquetPartFiles(dir)), 1L)
})

test_that("a part at the top of a hive-partitioned directory is an error that names it", {
    # DuckDB reads the partition column only when every file has it, and arrow
    # reads it when any file has it, so the columns that they report disagree.
    dir <- .mk_resource(2L, hive = TRUE)
    on.exit(unlink(dir, recursive = TRUE))
    .write_part(dir, "stray.parquet")
    err <- tryCatch(DuckDBDataFrame(dir), error = function(e) e)
    expect_s3_class(err, "duckdbdataframe_mixed_layout")
    expect_s3_class(err, "duckdbdataframe_error")
    expect_match(conditionMessage(err), "'stray.parquet'", fixed = TRUE)
    expect_match(conditionMessage(err), basename(dir), fixed = TRUE)
    expect_identical(err$files, "stray.parquet")
    # without the stray file the directory reads again
    unlink(file.path(dir, "stray.parquet"))
    expect_identical(.nrow_read(dir), 6L)
})

test_that("a file with glob characters in its name is read as itself, and a pattern is still a pattern", {
    base <- tempfile()
    dir.create(base)
    on.exit(unlink(base, recursive = TRUE))
    arrow::write_parquet(data.frame(v = 1:2), file.path(base, "a[1].parquet"))
    arrow::write_parquet(data.frame(v = 99L), file.path(base, "a1.parquet"))
    expect_identical(sort(as.data.frame(DuckDBDataFrame(file.path(base, "a[1].parquet")))$v), 1:2)
    csv <- file.path(base, "b*.csv")
    write.csv(data.frame(v = 5:7), csv, row.names = FALSE)
    write.csv(data.frame(v = 0L), file.path(base, "bx.csv"), row.names = FALSE)
    expect_identical(sort(as.data.frame(DuckDBDataFrame(csv))$v), 5:7)
    # a pattern that names no file is a pattern
    dir <- .mk_resource(3L)
    on.exit(unlink(dir, recursive = TRUE), add = TRUE)
    expect_identical(.nrow_read(dir), 9L)
    expect_identical(nrow(as.data.frame(DuckDBDataFrame(file.path(dir, "part-*.parquet")))), 9L)
})
