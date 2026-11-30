# Fixtures for a resource, a directory of Parquet files, and the ways such a
# directory is damaged after it was written. Each part has the rows
# 1..rows_per_part of its own, offset so that the values are distinct, which lets
# a test tell which files a read used.

# A resource of 'n_parts' files, 'rows_per_part' rows each, in a new directory.
# With 'hive' each file is in a directory of its own, g=<i>/part-0.parquet, the
# layout that a partitioned write makes. Returns the path.
.mk_resource <- function(n_parts = 2L, hive = FALSE, rows_per_part = 3L) {
    dir <- tempfile("resource")
    dir.create(dir)
    for (i in seq_len(n_parts)) {
        df <- data.frame(v = (i - 1L) * rows_per_part + seq_len(rows_per_part))
        if (hive) {
            sub <- file.path(dir, paste0("g=", i))
            dir.create(sub)
            arrow::write_parquet(df, file.path(sub, "part-0.parquet"))
        } else {
            arrow::write_parquet(df, file.path(dir, sprintf("part-%d.parquet", i - 1L)))
        }
    }
    dir
}

# One part file written to 'where' (a path under 'dir', made if need be).
.write_part <- function(dir, where, v = 100L) {
    path <- file.path(dir, where)
    dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
    arrow::write_parquet(data.frame(v = v), path)
    invisible(path)
}

# Damage a resource the way a copy, a sync or a cleanup does. Returns 'dir'.
.damage <- function(dir, kind) {
    parts <- list.files(dir, "[.]parquet$", recursive = TRUE, full.names = TRUE)
    switch(kind,
           delete_part     = unlink(parts[length(parts)]),
           delete_hive_dir = unlink(dirname(parts[length(parts)]), recursive = TRUE),
           stray_copy      = file.copy(parts[1L], file.path(dirname(parts[1L]), "copy-of-part.parquet")),
           stray_hidden    = .write_part(dir, ".hidden.parquet"),
           stray_underscore = .write_part(dir, "_x.parquet"),
           stray_subdir    = .write_part(dir, file.path("sub", "x.parquet")),
           truncate        = writeBin(readBin(parts[1L], "raw", 40L), parts[1L]),
           appledouble     = writeBin(as.raw(c(0, 5, 22, 7)), file.path(dirname(parts[1L]), "._part-0.parquet")),
           stop("unknown damage '", kind, "'"))
    invisible(dir)
}

# Number of rows that a read of 'dir' returns.
.nrow_read <- function(dir) nrow(as.data.frame(DuckDBDataFrame::DuckDBDataFrame(dir)))
