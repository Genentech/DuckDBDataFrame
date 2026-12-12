#' Parquet I/O utilities for the DuckDB package suite
#'
#' Shared append validation, SQL \code{COPY TO} helpers, and lazy
#' \linkS4class{DuckDBTable} export used by \pkg{BiocDuckDB} and
#' \pkg{DuckDBArray}. End users should call
#' \code{\link[BiocDuckDB]{writeParquet}} or
#' \code{\link[DuckDBArray]{writeCoordArray}} rather than these functions
#' directly.
#'
#' @param offset Non-negative integer scalar; global index shift for flat
#'   table append (\code{\link{validateAppendOffset}}).
#' @param path Directory containing Parquet files or hive partitions.
#' @param text Character vector of messages or paths whose secrets (the user and
#'   password of a URL, and the value of every parameter of its query string or
#'   fragment) are taken out by \code{redactSecrets}.
#' @param rows Logical; whether \code{resourceStamps} sums the rows of the
#'   parts from their footers. \code{FALSE} counts the parts only and reads no
#'   file.
#' @param columns Character vector of column names required in an existing
#'   dataset schema.
#' @param arrowtypes Named list of \code{\link[arrow]{DataType}} objects or
#'   length-one character Arrow type names (names must match \code{columns}).
#'   \code{NULL} elements adopt the on-disk type; non-\code{NULL} elements must
#'   match the existing type exactly (\code{\link{reconcileParquetSchema}}).
#' @param indexcols Character vector of index column names for hive layout.
#' @param grid_suffix Partition directory suffix (e.g. \code{"group__"}).
#' @param grid \link[S4Arrays]{ArrayGrid} for the current write slab.
#' @param along Integer index of the append dimension along which
#'   \code{group_offset} applies.
#' @param group_offset Partition-group offset along \code{along} for hive
#'   append.
#' @param part Non-negative integer; flat \code{part-<n>.parquet} index.
#' @param part_digits Zero-padding width for \code{part} in the filename.
#' @param append Logical; enable flat multi-part append
#'   (\code{\link{setupFlatParquetWrite}}).
#' @param indexcol Optional index column name; when set, \code{offset} is
#'   validated in \code{\link{setupFlatParquetWrite}}.
#' @param reconcile_columns Character vector of columns to pin on append via
#'   \code{\link{reconcileParquetSchema}}.
#' @param create Logical; create \code{path} when missing
#'   (\code{\link{setupFlatParquetWrite}}).
#' @param conn DBI connection for \code{\link{quoteSQLColumns}} and
#'   \code{\link{splitParquetPart}}.
#' @param cols Character vector of column names to quote.
#' @param n_parts Number of files to split into
#'   (\code{\link{splitParquetPart}}).
#' @param query_sql Inner \code{SELECT} (or \code{SELECT ... WHERE ...}) for
#'   \code{\link{buildParquetCopySQL}}.
#' @param target_path Destination file or directory path for
#'   \code{\link{buildParquetCopySQL}}.
#' @param order_cols Optional character vector of \code{ORDER BY} expressions
#'   (pre-quoted identifiers or SQL expressions).
#' @param partition_by Optional character vector of hive partition column names
#'   (pre-quoted identifiers) for \code{PARTITION_BY}.
#' @param row_group_size Optional integer \code{ROW_GROUP_SIZE}. Used by
#'   \code{\link{buildParquetCopySQL}} and by
#'   \code{\link{writeDuckDBTableParquet}}, which defaults it to \code{491520L}
#'   (240 x the 2048 DuckDB \code{STANDARD_VECTOR_SIZE}) to match the convention
#'   used by the coord-array
#'   and flat arrow writers; previously the lazy export fell back to DuckDB's
#'   122880 default.
#' @param x A \linkS4class{DuckDBTable} object
#'   (\code{\link{writeDuckDBTableParquet}}).
#' @param indexcol Optional index column name for lazy table export.
#' @param keycol Optional primary-key column name for lazy table export.
#' @param dimtbl Optional single-row \link[S4Vectors]{DataFrame-class} of
#'   partition columns.
#' @param level Integer \code{zstd} compression level for
#'   \code{\link{resolveParquetCompression}}.
#' @param compression Codec name for \code{\link{buildParquetCopySQL}};
#'   defaults to \code{\link{resolveParquetCompression}}.
#' @param names Character vector of the column names of a table that is to be
#'   written (\code{\link{checkParquetColumnNames}}), or of the entries of an
#'   object that are written as files or directories
#'   (\code{\link{checkEntryNames}}).
#' @param existing Character vector of the names that a fresh name has to differ
#'   from.
#' @param stem,stems Name, or names, to start from; a suffix \code{_1},
#'   \code{_2}, ... is added until the name differs from \code{existing},
#'   ignoring case.
#' @param kind Single string that says what \code{names} are, as in
#'   \code{"assays"}, for the message of \code{\link{checkEntryNames}}.
#' @param reserved Optional character vector of names that
#'   \code{\link{checkEntryNames}} refuses, ignoring case.
#' @param compression_level Optional integer compression level for
#'   \code{\link{buildParquetCopySQL}}; defaults to
#'   \code{\link{resolveParquetCompression}} and is omitted from the SQL
#'   when \code{NULL}.
#'
#' @return
#' \describe{
#'   \item{\code{validateAppendOffset}}{Integer scalar.}
#'   \item{\code{checkParquetColumnNames}}{\code{names}, invisibly.}
#'   \item{\code{checkEntryNames}}{\code{names}, invisibly.}
#'   \item{\code{freshName}, \code{freshNames}}{A name, or names, for a column
#'     that code adds next to the columns of the user, that cannot be taken for
#'     one of them: DuckDB treats names that differ in the case of A-Z as one.}
#'   \item{\code{checkWritable}}{A list of class \code{checkWritable} with
#'     \code{writable} (logical), \code{columns} (the names of the columns that
#'     \code{writeDuckDBTableParquet} writes, in order) and \code{problems} (the
#'     message of the refusal, if there is one). Nothing is written.}
#'   \item{\code{resolveParquetCompression}}{Named list with
#'     \code{compression} and \code{compression_level}: \code{"zstd"} and
#'     \code{level} when \code{\link[arrow]{codec_is_available}("zstd")} is
#'     \code{TRUE}, otherwise \code{"snappy"} and \code{NULL}.}
#'   \item{\code{parquetPartFiles}}{A character vector of the paths of the
#'     part files of a resource, sorted in the C locale, or \code{character(0)}
#'     when there are none.}
#'   \item{\code{redactSecrets}}{\code{text} with the secrets of a URL replaced by
#'     \code{***}.}
#'   \item{\code{resourceStamps}}{A list with \code{parts}, the number of
#'     part files of the resource (\code{\link{parquetPartFiles}}), and, unless
#'     \code{rows = FALSE}, \code{rows}, the number of rows of those files, as a
#'     double. Only the footers of the files are read. A part that is not a
#'     Parquet file is an error of class \code{duckdbdataframe_unreadable_part}
#'     that names the file.}
#'   \item{\code{readParquetSchema}}{\code{\link[arrow]{Schema}} object.}
#'   \item{\code{reconcileParquetSchema}}{Named list of resolved
#'     \code{DataType} objects.}
#'   \item{\code{checkHiveAppendPartitions}, \code{checkAppendPart}}{
#'     \code{NULL}, invisibly.}
#'   \item{\code{parquetPartPath}}{Character path to a \code{part-*.parquet}
#'     file.}
#'   \item{\code{validateWriteParquetPart}}{Integer scalar or \code{NULL}.}
#'   \item{\code{setupFlatParquetWrite}}{Named list with validated flat-write
#'     parameters (\code{path}, \code{part}, \code{offset}, \code{pq_path},
#'     \code{flat_part}, \code{subsequent_part}).}
#'   \item{\code{escapeSQLPath}}{Escaped path string.}
#'   \item{\code{quoteSQLColumns}}{Character vector of quoted identifiers.}
#'   \item{\code{buildParquetCopySQL}}{Complete \code{COPY TO} SQL string.}
#'   \item{\code{writeDuckDBTableParquet}}{List with \code{path}, \code{dir},
#'     \code{nrow}, \code{sample_df}, \code{colnames}, \code{part},
#'     \code{append}, and \code{subsequent_part}.}
#'   \item{\code{splitParquetPart}}{Character vector of the resulting
#'     \code{part-*.parquet} paths, invisibly.}
#' }
#'
#' @details
#' These functions implement the shared append contract (fail before write,
#' no silent overwrite):
#' \itemize{
#'   \item Flat sample/feature tables use \code{part-*.parquet} files;
#'     \code{checkAppendPart} and \code{reconcileParquetSchema} apply.
#'   \item Hive-partitioned coord arrays use
#'     \code{<index><suffix>=<n>/} directories;
#'     \code{checkHiveAppendPartitions} guards partition collisions.
#'   \item \code{readParquetSchema} reads the first \code{*.parquet} file
#'     found under \code{path} (recursive search).
#'   \item \code{checkParquetColumnNames} is an error when two columns have the
#'     same name, ignoring case. DuckDB, which reads these files, treats column
#'     names as case-insensitive, so a query for \code{"sex"} on a file that
#'     has both \code{Sex} and \code{sex} returns the values of \code{Sex}
#'     without a message, and \code{SELECT *} renames the second to
#'     \code{sex_1}. DuckDB ignores the case of the letters A to Z only, so a
#'     letter with an accent and the same letter without one are two columns. It
#'     is also an error when a name is \code{NA} or empty, or when \code{names}
#'     is not a character vector.
#'   \item \code{checkEntryNames} is the check for names that become the names
#'     of files or directories, as the names of the assays of an experiment do.
#'     It is an error when a name is \code{NA} or empty, has a \code{/}, a
#'     backslash or a control character, is \code{"."} or \code{".."}, is one
#'     of \code{reserved}, or is the same as another name ignoring case, as
#'     \code{counts} and \code{Counts} are one file on macOS and Windows.
#'   \item \code{writeDuckDBTableParquet} is an error when a column of the table
#'     has the name of the index, of the row names or of a column of
#'     \code{dimtbl}, as the column would be read back as that index, those row
#'     names or that column. Only the names that the writer reserves are
#'     refused: a column named \code{__x__} is not, as long as the name is not
#'     one that is written.
#' }
#'
#' @author Patrick Aboyoun
#'
#' @seealso
#' \code{\link[BiocDuckDB]{writeParquet}},
#' \code{\link[DuckDBArray]{writeCoordArray}}
#'
#' @aliases validateAppendOffset
#' @aliases parquetPartFiles
#' @aliases resourceStamps
#' @aliases redactSecrets
#' @aliases readParquetSchema
#' @aliases reconcileParquetSchema
#' @aliases checkHiveAppendPartitions
#' @aliases checkAppendPart
#' @aliases parquetPartPath
#' @aliases validateWriteParquetPart
#' @aliases setupFlatParquetWrite
#' @aliases escapeSQLPath
#' @aliases quoteSQLColumns
#' @aliases checkParquetColumnNames
#' @aliases checkEntryNames
#' @aliases freshName
#' @aliases freshNames
#' @aliases checkWritable
#' @aliases resolveParquetCompression
#' @aliases buildParquetCopySQL
#' @aliases writeDuckDBTableParquet
#' @aliases splitParquetPart
#'
#' @examples
#' path <- tempfile()
#' dir.create(path)
#' on.exit(unlink(path, recursive = TRUE), add = TRUE)
#' pq <- file.path(path, "part-0.parquet")
#' arrow::write_parquet(data.frame(x = 1:3L, y = letters[1:3]), pq)
#' validateAppendOffset(0L)
#' readParquetSchema(path, columns = c("x", "y"))
#' tbl <- DuckDBTable(pq)
#' quoteSQLColumns(dbconn(tbl), c("x", "y"))
#'
#' path2 <- tempfile()
#' dir.create(path2)
#' on.exit(unlink(path2, recursive = TRUE), add = TRUE)
#' arrow::write_parquet(data.frame(x = 1:100L), file.path(path2, "part-0.parquet"))
#' splitParquetPart(path2, n_parts = 4L)
#' list.files(path2)
#'
#' @keywords internal
#'
#' @name parquet-io
NULL

### - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
### Validation
###

#' @export
#' @importFrom S4Vectors isSingleNumber
#' @rdname parquet-io
validateAppendOffset <- function(offset) {
    if (!isSingleNumber(offset) || is.na(offset) || offset < 0 ||
        offset != round(offset)) {
        stop("'offset' must be a single non-negative integer")
    }
    # Keep 32-bit offsets as integer so index columns narrow exactly as before;
    # widen to a whole-number double only when the offset exceeds the 32-bit
    # range, so a resource with more than ~2.1e9 rows can stream without the
    # as.integer() overflow that turns the offset into NA.
    if (offset <= .Machine$integer.max) as.integer(offset) else offset
}

#' @importFrom arrow ParquetFileReader ReadableFile
.parquetFileSchema <- function(path) {
    con <- ReadableFile$create(path)
    on.exit(try(con$close(), silent = TRUE), add = TRUE)
    ParquetFileReader$create(con)$GetSchema()
}

.PARQUET_EXTENSIONS <- c("parquet", "pq", "parq")

#' @export
#' @rdname parquet-io
#' @examples
#' dir <- tempfile()
#' dir.create(dir)
#' arrow::write_parquet(data.frame(x = 1:3), file.path(dir, "part-0.parquet"))
#' file.create(file.path(dir, "_SUCCESS"))
#' basename(parquetPartFiles(dir))
parquetPartFiles <- function(path) {
    if (!is.character(path) || length(path) != 1L || is.na(path)) {
        stop("'path' must be a single string")
    }
    if (dir.exists(path)) {
        files <- list.files(path,
                            pattern = paste0("[.](", paste(.PARQUET_EXTENSIONS, collapse = "|"), ")$"),
                            ignore.case = TRUE, recursive = TRUE,
                            all.files = TRUE, full.names = TRUE)
        # a directory that is named like a part is not a part
        files <- files[!dir.exists(files)]
        return(sort(enc2utf8(files), method = "radix"))
    }
    if (file.exists(path)) path else character()
}

#' @importFrom arrow ParquetFileReader ReadableFile
.parquetFileRows <- function(file) {
    tryCatch({
        con <- ReadableFile$create(file)
        on.exit(try(con$close(), silent = TRUE), add = TRUE)
        as.numeric(ParquetFileReader$create(con)$num_rows)
    }, error = function(e) {
        .stopClassed("duckdbdataframe_unreadable_part",
                     sprintf("the part '%s' is not a readable Parquet file: %s",
                             file, sub("\n.*$", "", conditionMessage(e))),
                     parent = e, file = file)
    })
}

#' @export
#' @rdname parquet-io
#' @examples
#' dir <- tempfile()
#' dir.create(dir)
#' arrow::write_parquet(data.frame(x = 1:3), file.path(dir, "part-0.parquet"))
#' arrow::write_parquet(data.frame(x = 4:5), file.path(dir, "part-1.parquet"))
#' resourceStamps(dir)
resourceStamps <- function(path, rows = TRUE) {
    if (!isTRUE(rows) && !isFALSE(rows)) {
        stop("'rows' must be TRUE or FALSE")
    }
    files <- parquetPartFiles(path)
    out <- list(parts = length(files))
    if (rows) {
        # a double, since a resource can hold more rows than an integer does
        out[["rows"]] <- sum(vapply(files, .parquetFileRows, numeric(1L),
                                    USE.NAMES = FALSE))
    }
    out
}

.partGlob <- function(dir, files = parquetPartFiles(dir)) {
    exts <- unique(tolower(sub("^.*[.]", "", basename(files))))
    cls <- vapply(exts, function(ext) {
        paste(sprintf("[%s%s]", substring(ext, seq_len(nchar(ext)), seq_len(nchar(ext))),
                      toupper(substring(ext, seq_len(nchar(ext)), seq_len(nchar(ext))))),
              collapse = "")
    }, character(1L))
    file.path(.escapeGlob(dir), "**", paste0("*.", cls))
}

#' @export
#' @rdname parquet-io
readParquetSchema <- function(path, columns = NULL) {
    files <- parquetPartFiles(path)
    if (length(files) == 0L) {
        stop("'append = TRUE' but no parquet files found under ", path)
    }
    sch <- .parquetFileSchema(files[1L])
    if (!is.null(columns)) {
        missing_fields <- setdiff(columns, names(sch))
        if (length(missing_fields) > 0L) {
            stop("schema mismatch: dataset at ", path, " lacks field(s) ",
                 paste(vapply(missing_fields, shQuote, character(1L)),
                       collapse = ", "))
        }
    }
    sch
}

#' @export
#' @rdname parquet-io
reconcileParquetSchema <- function(path, columns, arrowtypes) {
    sch <- readParquetSchema(path, columns = columns)
    resolved <- vector("list", length(columns))
    names(resolved) <- columns
    for (nm in columns) {
        existing <- sch$GetFieldByName(nm)$type
        arrow_type <- arrowtypes[[nm]]
        if (is.null(arrow_type)) {
            resolved[[nm]] <- existing
        } else if (is.character(arrow_type)) {
            if (!identical(arrow_type, existing$ToString())) {
                stop("append schema mismatch on '", nm,
                     "': existing type is ", existing$ToString(),
                     ", supplied type is ", arrow_type)
            }
            resolved[[nm]] <- existing
        } else if (!arrow_type$Equals(existing)) {
            stop("append schema mismatch on '", nm,
                 "': existing type is ", existing$ToString(),
                 ", supplied type is ", arrow_type$ToString())
        } else {
            resolved[[nm]] <- arrow_type
        }
    }
    resolved
}

#' @export
#' @rdname parquet-io
checkHiveAppendPartitions <-
function(path, indexcols, grid_suffix, grid, along, group_offset)
{
    ndim <- length(indexcols)
    dim_grid <- dim(grid)
    pfx1 <- paste0(indexcols[1L], grid_suffix, "=")

    top <- list.files(path, all.files = FALSE, full.names = FALSE,
                      no.. = TRUE)
    top_dirs <- list.dirs(path, full.names = FALSE, recursive = FALSE)
    loose <- setdiff(top, top_dirs)
    bad_dirs <- top_dirs[!startsWith(top_dirs, pfx1)]
    if (length(loose) > 0L || length(bad_dirs) > 0L) {
        stop("'append = TRUE' requires a hive-partitioned dataset at ",
             path, " (expected subdirectories '", pfx1,
             "<n>'); found unexpected entries: ",
             paste(c(loose, bad_dirs), collapse = ", "))
    }

    groups <- lapply(seq_len(ndim), function(k) seq_len(dim_grid[k]))
    groups[[along]] <- group_offset + seq_len(dim_grid[along])
    cells <- do.call(expand.grid,
                     c(groups, list(KEEP.OUT.ATTRS = FALSE)))
    for (i in seq_len(nrow(cells))) {
        cell <- as.integer(cells[i, ])
        parts <- paste0(indexcols, grid_suffix, "=", cell)
        target <- do.call(file.path, c(list(path), as.list(parts)))
        if (dir.exists(target)) {
            stop("'append = TRUE' would write into an existing partition: ",
                 target,
                 " (check 'group_offset' -- it must skip past every ",
                 "previously-written partition along dimension ", along,
                 ")")
        }
    }
    invisible(NULL)
}

#' @export
#' @importFrom S4Vectors isSingleNumber
#' @rdname parquet-io
checkAppendPart <- function(path, part, part_digits = 0L) {
    part <- validateWriteParquetPart(part)
    target <- parquetPartPath(path, part, part_digits)
    if (file.exists(target)) {
        stop("target file already exists: ", target,
             " (refusing to overwrite; choose a different 'part')")
    }
    invisible(NULL)
}

### - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
### Flat table paths and setup
###
### Mirrors the writeCoordArray preamble (.validateAppend / .setupCoordWrite)
### for part-*.parquet flat layout used by writeParquet and
### writeDuckDBTableParquet.
###

#' @export
#' @importFrom S4Vectors isSingleNumber
#' @rdname parquet-io
parquetPartPath <- function(path, part, part_digits = 0L) {
    part <- validateWriteParquetPart(part)
    fmt <- if (part_digits > 0L) {
        paste0("part-%0", as.integer(part_digits), "d.parquet")
    } else {
        "part-%d.parquet"
    }
    file.path(path, sprintf(fmt, as.integer(part)))
}

#' @export
#' @importFrom S4Vectors isSingleNumber
#' @rdname parquet-io
validateWriteParquetPart <- function(part) {
    if (is.null(part)) {
        return(NULL)
    }
    if (!isSingleNumber(part) || part != as.integer(part) || part < 0L) {
        stop("'part' must be NULL or a single non-negative integer")
    }
    as.integer(part)
}

#' @export
#' @importFrom S4Vectors isTRUEorFALSE
#' @rdname parquet-io
setupFlatParquetWrite <-
function(path, append = FALSE, offset = 0L, part = NULL, part_digits = 0L,
         indexcol = NULL, reconcile_columns = NULL, create = TRUE)
{
    if (!isTRUEorFALSE(append)) {
        stop("'append' must be TRUE or FALSE")
    }
    if (create && !dir.exists(path)) {
        dir.create(path, recursive = TRUE)
    }

    part <- validateWriteParquetPart(part)
    if (isTRUE(append) && is.null(part)) {
        stop("'append = TRUE' requires 'part'")
    }
    if (!is.null(part) && isTRUE(append)) {
        checkAppendPart(path, part, part_digits)
    }

    flat_part <- !is.null(part)
    if (!flat_part && !isTRUE(append)) {
        part <- 0L
        flat_part <- TRUE
    }

    offset <- validateAppendOffset(offset)

    if (isTRUE(append) && length(reconcile_columns)) {
        reconcileParquetSchema(
            path, reconcile_columns,
            setNames(rep(list(NULL), length(reconcile_columns)), reconcile_columns)
        )
    }

    list(path = path,
         part = part,
         part_digits = part_digits,
         offset = offset,
         pq_path = parquetPartPath(path, part, part_digits),
         flat_part = flat_part,
         subsequent_part = isTRUE(append) && !is.null(part) && as.integer(part) > 0L)
}

### - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
### Shared SQL utilities
###
### Used by writeDuckDBTableParquet (flat) and DuckDBArray writeCoordArray
### (hive PARTITION_BY) for consistent COPY TO defaults.
###

#' @export
#' @rdname parquet-io
escapeSQLPath <- function(path) {
    gsub("'", "''", path, fixed = TRUE)
}

#' @export
#' @importFrom DBI dbQuoteIdentifier
#' @rdname parquet-io
quoteSQLColumns <- function(conn, cols) {
    vapply(cols, function(col) {
        as.character(dbQuoteIdentifier(conn, col))
    }, character(1L), USE.NAMES = FALSE)
}

.foldAscii <- function(x) {
    chartr("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz", x)
}

#' @export
#' @rdname parquet-io
freshName <- function(existing, stem) {
    taken <- .foldAscii(as.character(existing))
    name <- stem
    i <- 0L
    while (.foldAscii(name) %in% taken) {
        i <- i + 1L
        name <- sprintf("%s_%d", stem, i)
    }
    name
}

#' @export
#' @rdname parquet-io
freshNames <- function(existing, stems) {
    out <- character(length(stems))
    for (i in seq_along(stems))
        out[i] <- freshName(c(existing, out[seq_len(i - 1L)]), stems[i])
    out
}

.formatNames <- function(x) {
    paste(sprintf("'%s'", x), collapse = ", ")
}

#' @export
#' @rdname parquet-io
checkParquetColumnNames <- function(names) {
    if (!is.character(names))
        stop("the names of the columns must be a character vector, not ",
             if (is.null(names)) "NULL" else class(names)[1L], call. = FALSE)
    if (anyNA(names))
        stop("the names of the columns must not be NA; the columns at ",
             "positions ", paste(which(is.na(names)), collapse = ", "),
             " have no name", call. = FALSE)
    if (any(!nzchar(names)))
        stop("the names of the columns must not be empty; the columns at ",
             "positions ", paste(which(!nzchar(names)), collapse = ", "),
             " have no name", call. = FALSE)
    folded <- .foldAscii(names)
    same <- duplicated(folded) | duplicated(folded, fromLast = TRUE)
    if (any(same)) {
        groups <- split(names[same], folded[same])
        found <- vapply(groups, .formatNames, character(1L))
        stop("these columns have the same name, ignoring case: ",
             paste0("(", found, ")", collapse = " "), ". DuckDB treats column ",
             "names as case-insensitive, so a query for one of them returns the ",
             "values of the other without a message. Rename the columns before ",
             "writing.", call. = FALSE)
    }
    invisible(names)
}

#' @export
#' @rdname parquet-io
checkEntryNames <- function(kind, names, reserved = NULL) {
    if (!is.character(kind) || length(kind) != 1L || is.na(kind))
        stop("'kind' must be a single string")
    if (is.null(names) || length(names) == 0L)
        return(invisible(character()))
    if (!is.character(names))
        stop("the names of the ", kind, " must be a character vector, not ",
             class(names)[1L], call. = FALSE)
    if (anyNA(names) || any(!nzchar(names)))
        stop("the names of the ", kind, " must not be NA or empty; ",
             "those at positions ",
             paste(which(is.na(names) | !nzchar(names)), collapse = ", "),
             " are. Name every one of them.", call. = FALSE)
    bad <- grepl("[/\\\\]", names) | names %in% c(".", "..") |
        grepl("[[:cntrl:]]", names)
    if (any(bad))
        stop("the names of the ", kind, " become file names, and these cannot: ",
             .formatNames(names[bad]), ". A name must not contain '/', a backslash ",
             "or a control character, and must not be '.' or '..'. Rename them.",
             call. = FALSE)
    if (!is.null(reserved)) {
        taken <- names[.foldAscii(names) %in% .foldAscii(reserved)]
        if (length(taken))
            stop("the names of the ", kind, " include names that are reserved: ",
                 .formatNames(unique(taken)), ". Rename them.", call. = FALSE)
    }
    folded <- .foldAscii(names)
    same <- duplicated(folded) | duplicated(folded, fromLast = TRUE)
    if (any(same)) {
        groups <- split(names[same], folded[same])
        found <- vapply(groups, .formatNames, character(1L))
        stop("the ", kind, " include names that are the same, ignoring case: ",
             paste0("(", found, ")", collapse = " "), ". They would be written ",
             "to the same file on some systems. Rename them.", call. = FALSE)
    }
    invisible(names)
}

#' @export
#' @rdname parquet-io
resolveParquetCompression <- function(level = 3L) {
    if (arrow::codec_is_available("zstd")) {
        list(compression = "zstd", compression_level = level)
    } else {
        list(compression = "snappy", compression_level = NULL)
    }
}

#' @export
#' @importFrom S4Vectors isSingleNumber
#' @rdname parquet-io
buildParquetCopySQL <-
function(query_sql, target_path, order_cols = NULL, partition_by = NULL,
         row_group_size = NULL, append = FALSE,
         compression = resolveParquetCompression()[["compression"]],
         compression_level = resolveParquetCompression()[["compression_level"]])
{
    order_clause <- if (!is.null(order_cols) && length(order_cols) > 0L) {
        sprintf(" ORDER BY %s", paste(order_cols, collapse = ", "))
    } else {
        ""
    }

    options <- c("FORMAT PARQUET", sprintf("COMPRESSION %s", compression))
    if (!is.null(compression_level)) {
        options <- c(options,
                     sprintf("COMPRESSION_LEVEL %d", as.integer(compression_level)))
    }
    if (!is.null(row_group_size)) {
        if (!isSingleNumber(row_group_size) ||
            row_group_size != as.integer(row_group_size) ||
            row_group_size <= 0L) {
            stop("'row_group_size' must be a single positive integer")
        }
        options <- c(options, sprintf("ROW_GROUP_SIZE %d", as.integer(row_group_size)))
    }
    if (!is.null(partition_by) && length(partition_by) > 0L) {
        options <- c(options,
                     sprintf("PARTITION_BY (%s)", paste(partition_by, collapse = ", ")))
    }
    if (isTRUE(append)) {
        options <- c(options, "APPEND")
    }

    sprintf(
        "COPY (%s%s) TO '%s' (%s)",
        query_sql, order_clause, escapeSQLPath(target_path),
        paste(options, collapse = ", "))
}

### - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
### Lazy flat table export
###
### SQL COPY TO for DuckDBTable objects; preflight via setupFlatParquetWrite.
###

.hasKeyAlias <- function(x, key_src) {
    if (has_row_number(x) || length(x@keycols) != 1L)
        return(FALSE)
    identical(names(x@keycols)[1L], key_src) && .hasKeyLabels(x@keycols[[1L]])
}

#' @importFrom dplyr copy_to inner_join select
.addKeyAlias <- function(x, conn, key_src) {
    keys <- x@keycols[[1L]]
    names_col <- freshName(c(colnames(conn), key_src), "__alias__")
    mapping <- setNames(data.frame(unname(keys), names(keys), stringsAsFactors = FALSE),
                        c(key_src, names_col))
    mapping <- copy_to(dbconn(x), mapping, name = basename(tempfile("keyalias_")),
                       temporary = TRUE, overwrite = FALSE)
    conn <- inner_join(conn, mapping, by = key_src)
    others <- setdiff(colnames(conn), c(key_src, names_col))
    select(conn, !!!c(setNames(lapply(others, as.name), others),
                      setNames(list(as.name(names_col)), key_src)))
}

.tableKeycolName <- function(x, keycol) {
    if (is.null(keycol))
        return(NULL)
    kcols <- keynames(x)
    if (keycol %in% kcols)
        return(keycol)
    if (length(kcols) == 1L)
        return(kcols)
    NULL
}

.dimtblSelectParts <- function(conn, dimtbl) {
    if (is.null(dimtbl) || ncol(dimtbl) == 0L)
        return(character())
    vapply(seq_len(ncol(dimtbl)), function(j) {
        nm <- colnames(dimtbl)[j]
        val <- dimtbl[[j]][1L]
        qnm <- as.character(dbQuoteIdentifier(conn, nm))
        if (is.character(val)) {
            sprintf("'%s' AS %s", gsub("'", "''", val, fixed = TRUE), qnm)
        } else if (is.numeric(val) && length(val) == 1L) {
            sprintf("%s AS %s", val, qnm)
        } else if (is.logical(val) && length(val) == 1L) {
            sprintf("%s AS %s", if (isTRUE(val)) "TRUE" else "FALSE", qnm)
        } else {
            stop("unsupported 'dimtbl' column type for column '", nm, "'")
        }
    }, character(1L))
}

.dimtblPerRow <- function(x, dimtbl) {
    if (is.null(dimtbl) || ncol(dimtbl) == 0L || nrow(dimtbl) == 1L)
        return(FALSE)
    if (as.numeric(nrow(dimtbl)) != as.numeric(nrow(x)))
        stop("'dimtbl' must have one row, or one row for each of the ", nrow(x),
             " rows of the table that is written, and it has ", nrow(dimtbl))
    TRUE
}

#' @importFrom dplyr copy_to inner_join
.joinDimtbl <- function(conn_x, dimtbl, pos_col, conn) {
    n <- ncol(dimtbl)
    taken <- colnames(conn_x)
    pos_dim <- freshName(taken, "__dimtbl_position__")
    dim_names <- freshNames(c(taken, pos_dim), sprintf("__dimtbl_%d__", seq_len(n)))
    cols <- c(list(seq_len(nrow(dimtbl))), lapply(seq_len(n), function(j) dimtbl[[j]]))
    df <- as.data.frame(setNames(cols, c(pos_dim, dim_names)),
                        stringsAsFactors = FALSE, check.names = FALSE)
    tmp <- copy_to(conn, df, name = basename(tempfile("dimtbl_")),
                   temporary = TRUE, overwrite = FALSE)
    list(conn = inner_join(conn_x, tmp, by = setNames(pos_dim, pos_col)),
         names = dim_names)
}

.duckdbIntTypeName <- function(arrow_type) {
    switch(arrowTypeToName(arrow_type),
           "int8"   = "TINYINT",
           "int16"  = "SMALLINT",
           "int32"  = "INTEGER",
           "int64"  = "BIGINT",
           "uint8"  = "UTINYINT",
           "uint16" = "USMALLINT",
           "uint32" = "UINTEGER",
           "uint64" = "UBIGINT",
           stop("unsupported __index__ integer type: ",
                arrowTypeToName(arrow_type)))
}

#' @importFrom dbplyr sql_render
#' @importFrom DBI dbQuoteIdentifier
#' @importFrom dplyr select
buildTableSelectSQL <-
function(x, indexcol = NULL, keycol = NULL, dimtbl = NULL, offset = 0L,
         index_type = NULL, conn = dbconn(x))
{
    if (!inherits(x, "DuckDBTable"))
        stop("'x' must be a DuckDBTable")
    conn_x <- tblconn(x, select = FALSE)
    data_cols <- colnames(x)
    kcols <- keynames(x)
    table_cols <- unique(c(data_cols, setdiff(kcols, data_cols)))
    key_src <- .tableKeycolName(x, keycol)

    # The index is the position of the row in the order of the object, which is
    # the stored order of its keys. Numbering the rows in the order DuckDB scans
    # the file would not do: a file that is not in key order then gets an index
    # that disagrees with the object, and a reader that keys the table by the
    # index gets the rows back in the order of the file. The position is held in
    # a column of its own, whose name is not that of any column of the query:
    # the key can be named like the index, as the keys of the sample and feature
    # tables of an experiment are, and would be overwritten. It is added to the
    # columns of the file, before the data columns are named, so that the join
    # does not have to select between names that differ only in case.
    pos_col <- freshName(c(colnames(conn_x), data_cols, kcols), "__position__")
    per_row <- .dimtblPerRow(x, dimtbl)
    if (!is.null(indexcol) || per_row)
        conn_x <- addRowPosition(x, conn_x, pos_col)
    dim_src <- NULL
    if (per_row) {
        joined <- .joinDimtbl(conn_x, dimtbl, pos_col, conn)
        conn_x <- joined$conn
        dim_src <- joined$names
    }
    # A key can stand for names: a table read from a file that stores a number
    # per row and the names of the rows elsewhere has numbers as the values of
    # its key and the names as the names of those values. The names are what is
    # written
    # as the key column, as rownames() gives them, and not the numbers.
    if (!is.null(key_src) && .hasKeyAlias(x, key_src))
        conn_x <- .addKeyAlias(x, conn_x, key_src)
    if (inherits(conn_x, "tbl_duckdb_connection") && length(x@datacols))
        conn_x <- .mutate_datacols(conn_x, x@datacols)

    # The outer SELECT reads the columns it needs under names of their own,
    # __w1__, __w2__, ... DuckDB binds a name without regard to case, so a query
    # that holds both Sex and sex returns the values of Sex for both. The query
    # below holds only the columns that are read, none of which can be mistaken
    # for another, and the names of the file are given in the outer SELECT.
    used <- character()
    ref <- function(src) {
        i <- match(src, used)
        if (is.na(i)) {
            used <<- c(used, src)
            i <- length(used)
        }
        sprintf("t.%s", as.character(dbQuoteIdentifier(conn, sprintf("__w%d__", i))))
    }

    select_parts <- character()
    output_names <- character()

    if (!is.null(indexcol)) {
        qidx <- as.character(dbQuoteIdentifier(conn, indexcol))
        idx_expr <- sprintf("(%s + %s)", format(offset, scientific = FALSE, trim = TRUE),
                            ref(pos_col))
        if (!is.null(index_type))
            idx_expr <- sprintf("CAST(%s AS %s)", idx_expr, index_type)
        select_parts <- c(select_parts, sprintf("%s AS %s", idx_expr, qidx))
        output_names <- c(output_names, indexcol)
    }

    if (!is.null(keycol) && !is.null(key_src)) {
        qdst <- as.character(dbQuoteIdentifier(conn, keycol))
        select_parts <- c(select_parts, sprintf("%s AS %s", ref(key_src), qdst))
        output_names <- c(output_names, keycol)
    }

    if (per_row) {
        select_parts <- c(select_parts, vapply(seq_len(ncol(dimtbl)), function(j) {
            sprintf("%s AS %s", ref(dim_src[j]),
                    as.character(dbQuoteIdentifier(conn, colnames(dimtbl)[j])))
        }, character(1L)))
    } else {
        select_parts <- c(select_parts, .dimtblSelectParts(conn, dimtbl))
    }
    if (!is.null(dimtbl) && ncol(dimtbl) > 0L)
        output_names <- c(output_names, colnames(dimtbl))

    roles <- c(
        setNames(rep("the row index", length(indexcol)), indexcol),
        setNames(rep("the row names", length(keycol)), keycol),
        if (!is.null(dimtbl) && ncol(dimtbl) > 0L)
            setNames(rep("a column of 'dimtbl'", ncol(dimtbl)), colnames(dimtbl)))
    for (col in table_cols) {
        if (!is.null(key_src) && identical(col, key_src))
            next
        if (!is.null(roles)) {
            hit <- match(.foldAscii(col), .foldAscii(names(roles)))
            if (!is.na(hit))
                stop("the table has a column named '", col, "', which is the name ",
                     "of ", roles[[hit]], " in the file that is written. Rename ",
                     "the column, or write the file under other names.",
                     call. = FALSE)
        }
        qcol <- as.character(dbQuoteIdentifier(conn, col))
        select_parts <- c(select_parts, sprintf("%s AS %s", ref(col), qcol))
        output_names <- c(output_names, col)
    }

    checkParquetColumnNames(output_names)
    if (length(select_parts) != length(output_names))
        stop("internal problem building table SELECT")

    for (i in seq_along(select_parts)) {
        if (!grepl(" AS ", select_parts[i], fixed = TRUE)) {
            qout <- as.character(dbQuoteIdentifier(conn, output_names[i]))
            select_parts[i] <- sprintf("%s AS %s", select_parts[i], qout)
        }
    }

    conn_x <- select(conn_x, !!!setNames(lapply(used, as.name),
                                         sprintf("__w%d__", seq_along(used))))
    tbl_q <- sql_render(conn_x)

    list(
        sql = sprintf("SELECT %s FROM (%s) t",
                      paste(select_parts, collapse = ", "), tbl_q),
        colnames = output_names,
        order_col = if (!is.null(indexcol)) {
            as.character(dbQuoteIdentifier(conn, indexcol))
        } else {
            NULL
        }
    )
}

#' @export
#' @rdname parquet-io
checkWritable <- function(x, indexcol = "__index__", keycol = "__name__", dimtbl = NULL) {
    built <- tryCatch(buildTableSelectSQL(x, indexcol = indexcol, keycol = keycol,
                                          dimtbl = dimtbl),
                      error = function(e) e)
    if (inherits(built, "error")) {
        return(structure(list(writable = FALSE, columns = character(),
                              problems = conditionMessage(built)),
                         class = "checkWritable"))
    }
    structure(list(writable = TRUE, columns = built[["colnames"]],
                   problems = character()),
              class = "checkWritable")
}

#' @export
print.checkWritable <- function(x, ...) {
    if (x$writable) {
        cat("writable, with the columns: ", paste(x$columns, collapse = ", "), "\n", sep = "")
    } else {
        cat("not writable:\n", paste0("  ", x$problems, collapse = "\n"), "\n", sep = "")
    }
    invisible(x)
}

# Mirrors, without reading anything back, the R class arrow::read_parquet()
# would assign to the just-written __index__ column: converting a DuckDB
# integer column through Arrow narrows BIGINT/UINTEGER down to a plain
# integer whenever every value in the full written column (offset+1 ..
# offset+n, not just the sample) fits in 32 bits, and never narrows UBIGINT
# at all. 'offset' and 'n' describe that full column, matching the range
# .duckdbIntTypeName()'s caller used to pick 'index_type' in the first
# place; the sample itself only ever needs the first 'sample_n' of those
# values. See test-parquet-io.R for the empirical basis (TINYINT/SMALLINT/
# INTEGER/UTINYINT/USMALLINT never need narrowing since they always fit).
#' @importFrom bit64 as.integer64
.sampleIndexColumn <- function(offset, sample_n, n, index_type) {
    vals <- offset + seq_len(sample_n)
    fits_int32 <- (offset + n) <= 2147483647
    switch(index_type,
        "TINYINT" = ,
        "SMALLINT" = ,
        "INTEGER" = ,
        "UTINYINT" = ,
        "USMALLINT" = as.integer(vals),
        "UINTEGER" = if (fits_int32) as.integer(vals) else as.double(vals),
        "BIGINT" = if (fits_int32) as.integer(vals) else as.integer64(vals),
        "UBIGINT" = as.double(vals),
        stop("unsupported index type for sample synthesis: ", index_type))
}

#' @describeIn parquet-io Lazy DuckDBTable SQL Parquet export.
#' @export
#' @importFrom DBI dbExecute dbSendQueryArrow dbFetchArrow dbClearResult
#' @importFrom arrow read_parquet as_arrow_table
writeDuckDBTableParquet <-
function(x, path, indexcol = "__index__", keycol = "__name__", dimtbl = NULL,
         append = FALSE, offset = 0L, part = NULL, part_digits = 0L,
         cluster_by = NULL, index_max = NULL, row_group_size = 491520L, ...)
{
    if (!inherits(x, "DuckDBTable"))
        stop("'x' must be a DuckDBTable")

    prep <- setupFlatParquetWrite(
        path, append = append, offset = offset, part = part,
        part_digits = part_digits, indexcol = indexcol,
        reconcile_columns = if (isTRUE(append) && !is.null(indexcol)) indexcol,
        create = TRUE)

    conn <- dbconn(x)

    n <- nrow(x)
    index_type <- NULL
    if (!is.null(indexcol)) {
        idx_arrow <- if (isTRUE(append)) {
            readParquetSchema(prep$path,
                              columns = indexcol)$GetFieldByName(indexcol)$type
        } else if (!is.null(index_max)) {
            arrowIntType(c(0, index_max))
        } else {
            arrowIntType(c(0, prep$offset + n))
        }
        index_type <- .duckdbIntTypeName(idx_arrow)
    }

    built <- buildTableSelectSQL(x, indexcol = indexcol, keycol = keycol,
                                 dimtbl = dimtbl, offset = prep$offset,
                                 index_type = index_type, conn = conn)
    # A clustering key (cluster_by) chooses the physical row order to make
    # row-group zonemaps prune range queries on its columns.
    spec <- .asClusterSpec(cluster_by)
    order_cols <- if (!is.null(spec)) {
        .clusterOrderSQL(conn, built$sql, spec, available = built$colnames)
    } else if (!is.null(built$order_col) && nzchar(built$order_col)) {
        built$order_col
    } else {
        NULL
    }
    copy_sql <- buildParquetCopySQL(built$sql, prep$pq_path,
                                    order_cols = order_cols,
                                    row_group_size = row_group_size)
    .withDuckDBError(DBI::dbExecute(conn, copy_sql), "write the Parquet file")

    # DuckDB has no categorical SQL type, so need to restore factor levels
    collevels <- x@collevels[intersect(names(x@collevels), built$colnames)]
    if (length(collevels) > 0L) {
        .applyFactorLevels(prep$pq_path, collevels, row_group_size)
    }

    sample_n <- min(100L, max(1L, n))

    # Re-derive the SELECT without the index expression (dropping indexcol
    # avoids rebuilding its "row_number() OVER (ORDER BY (SELECT 1))" -- a
    # window function that forces DuckDB to materialize the whole result
    # before a LIMIT can apply, measured slower than the old full-file
    # reread this replaces) and pull only 'sample_n' rows for schema
    # sampling, instead of reading the entire just-written part file back.
    sample_built <- buildTableSelectSQL(x, indexcol = NULL, keycol = keycol,
                                        dimtbl = dimtbl, conn = conn)
    sample_sql <- sprintf("%s LIMIT %d", sample_built$sql, sample_n)

    # Fetch through DuckDB's own Arrow export, not a plain DBI fetch: this
    # reuses the exact same arrow int64-downcast conversion that the old
    # arrow::read_parquet() reread relied on, so wide integer columns
    # (BIGINT/UINTEGER/...) infer the same schema type as before. A plain
    # DBI fetch uses duckdb's native (always-widen) conversion instead,
    # which disagrees with arrow's on R class for those columns.
    #
    # duckdb's Arrow export (dbSendQueryArrow()/dbFetchArrow()) requires the
    # 'nanoarrow' package internally, but only lists it under its own
    # Suggests (not a hard dependency of duckdb itself), so it is not
    # guaranteed to be installed. Fall back to the pre-optimization full-file
    # reread (slower, but avoids turning an environment without 'nanoarrow'
    # into a hard error) when it is not available.
    if (requireNamespace("nanoarrow", quietly = TRUE)) {
        qres <- dbSendQueryArrow(conn, sample_sql)
        on.exit(dbClearResult(qres), add = TRUE)
        sample_df <- as.data.frame(as_arrow_table(dbFetchArrow(qres)))

        if (!is.null(indexcol)) {
            # Use the LIMIT query's actual row count, not 'sample_n': an
            # empty 'x' still sets sample_n = 1L (see above) but returns
            # zero rows.
            idx_vals <- .sampleIndexColumn(prep$offset, nrow(sample_df), n, index_type)
            sample_df <- cbind(setNames(data.frame(idx_vals), indexcol), sample_df)
        }
    } else {
        # The full written file already has its real indexcol values (if
        # any), unlike 'sample_sql' above which deliberately omits it; no
        # separate synthesis step needed here.
        # mmap = FALSE so this read does not leave a mapping open on a file a
        # caller may go on to rewrite, rename, or split (blocked on Windows).
        sample_df <- as.data.frame(read_parquet(prep$pq_path, mmap = FALSE))
        if (nrow(sample_df) > sample_n) {
            sample_df <- sample_df[seq_len(sample_n), , drop = FALSE]
        }
    }

    # DuckDB/Arrow have no notion of 'collevels' (an R-level annotation on
    # the DuckDBTable, restored in the actual output file by
    # .applyFactorLevels() above); reapply it here too so the sample used
    # for schema inference reports factor columns exactly as the old
    # arrow::read_parquet() reread of the (already-restored) output file did.
    sample_collevels <- x@collevels[intersect(names(x@collevels), names(sample_df))]
    if (length(sample_collevels) > 0L) {
        sample_df <- .apply_collevels(sample_df, sample_collevels)
    }

    list(path = prep$pq_path,
         dir = prep$path,
         nrow = n,
         sample_df = sample_df,
         colnames = built$colnames,
         part = prep$part,
         append = append,
         subsequent_part = prep$subsequent_part)
}

### - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
### Splitting an existing flat part file
###
### Rebalances a single large part-*.parquet file into several smaller ones,
### in place, e.g. after a writer emitted everything into part-0.parquet and
### it turned out too large for the row-group pruning a directory of several
### moderately-sized files gets you. Row order is preserved: part 0 gets the
### first ~1/n_parts rows in on-disk order, part 1 the next ~1/n_parts, and so
### on, as if the original file had simply been cut into contiguous slices.
###
### This requires two explicit ORDER BYs, not one: ntile() OVER () and a bare
### "read the temp table back" both have UNDOCUMENTED order with DuckDB's
### parallel scan/join. There's no guarantee either coincides with on-disk
### file order, or is even the same from one query to the next. DuckDB's
### Parquet reader can expose true on-disk position directly via
### file_row_number=true, so both the ntile() bucketing and each part's COPY
### explicitly ORDER BY that column instead of relying on incidental order.
### The split assignment is still computed once and materialized into a temp
### table before any part is written, so which rows land in which part
### doesn't depend on DuckDB's scan order staying the same across the several
### separate COPY statements that follow; only the final ORDER BY does that
### work now, not the bucketing itself.
###
### DuckDB has no categorical/dictionary SQL type, so it flattens an Arrow
### dictionary-encoded column (an R factor, on write) to plain VARCHAR; the
### output would silently become character, and any level unused in the data
### (not recoverable from the written values alone) would be lost outright.
### Columns like this are detected from the source schema before the DuckDB
### step, and their factor()-ness is restored on each part afterward via a
### small arrow-only read/rewrite. DuckDB does the (expensive) row split,
### arrow does the (cheap, per-part, only-if-needed) factor fixup.
###

.findFactorColumns <- function(path) {
    sch <- .parquetFileSchema(path)
    nms <- names(sch)
    is_dict <- vapply(nms, function(nm) {
        inherits(sch$GetFieldByName(nm)$type, "DictionaryType")
    }, logical(1L))
    nms[is_dict]
}

#' @importFrom arrow read_parquet write_parquet
.applyFactorLevels <- function(files, levels_by_col, row_group_size) {
    cmp <- resolveParquetCompression()
    for (f in files) {
        # mmap = FALSE is required for Windows
        part <- read_parquet(f, mmap = FALSE)
        for (col in names(levels_by_col)) {
            info <- levels_by_col[[col]]
            part[[col]] <- factor(part[[col]], levels = info[["levels"]],
                                  ordered = info[["ordered"]])
        }
        write_parquet(part, f, compression = cmp[["compression"]],
                      compression_level = cmp[["compression_level"]],
                      chunk_size = row_group_size)
    }
    invisible(NULL)
}

#' @importFrom arrow read_parquet
#' @importFrom dplyr all_of
.restoreFactorColumns <- function(files, src, factor_cols, row_group_size) {
    # mmap = FALSE for the same reason as .applyFactorLevels(), and because
    # splitParquetPart() renames 'src' aside and then unlinks it once the parts
    # are in place; Windows blocks both operations while a mapping is open.
    levels_by_col <- lapply(factor_cols, function(col) {
        x <- read_parquet(src, col_select = all_of(col), mmap = FALSE)[[col]]
        list(levels = levels(x), ordered = is.ordered(x))
    })
    names(levels_by_col) <- factor_cols
    .applyFactorLevels(files, levels_by_col, row_group_size)
}

#' @describeIn parquet-io Split a directory's single flat
#'   \code{part-*.parquet} file into \code{n_parts} smaller ones, in place,
#'   preserving row order and factor columns.
#' @export
#' @importFrom DBI dbExecute
#' @importFrom S4Vectors isSingleNumber
splitParquetPart <-
function(path, n_parts, part_digits = 0L, conn = acquireDuckDBConn(),
         row_group_size = 491520L)
{
    if (!isSingleNumber(n_parts) || n_parts != as.integer(n_parts) ||
        n_parts < 1L) {
        stop("'n_parts' must be a single positive integer")
    }
    n_parts <- as.integer(n_parts)

    files <- list.files(path, pattern = "^part-.*\\.parquet$", full.names = TRUE)
    if (length(files) != 1L) {
        stop("'path' must contain exactly one 'part-*.parquet' file to ",
             "split; found ", length(files))
    }
    src <- files[1L]

    if (n_parts == 1L) {
        return(invisible(src))
    }

    factor_cols <- .findFactorColumns(src)

    file_cols <- names(.parquetFileSchema(src))
    if (.foldAscii("file_row_number") %in% .foldAscii(file_cols))
        stop("the file has a column named 'file_row_number', which DuckDB uses for ",
             "the number of a row of a file, so the file cannot be split. Rename ",
             "the column.", call. = FALSE)
    part_col <- freshName(file_cols, "__split_part__")
    qpart <- as.character(dbQuoteIdentifier(conn, part_col))
    tmp_tbl <- basename(tempfile("splitParquetPart_"))
    dbExecute(conn, sprintf(
        "CREATE TEMP TABLE %s AS SELECT *, ntile(%d) OVER (ORDER BY file_row_number) - 1 AS %s FROM read_parquet('%s', file_row_number = true)",
        tmp_tbl, n_parts, qpart, escapeSQLPath(src)))
    on.exit(dbExecute(conn, sprintf("DROP TABLE IF EXISTS %s", tmp_tbl)), add = TRUE)

    tmp_dir <- tempfile("split-parquet-")
    dir.create(tmp_dir)
    on.exit(unlink(tmp_dir, recursive = TRUE), add = TRUE)

    for (i in seq_len(n_parts) - 1L) {
        target <- parquetPartPath(tmp_dir, i, part_digits)
        select_sql <- sprintf(
            "SELECT * EXCLUDE (%s, file_row_number) FROM %s WHERE %s = %d",
            qpart, tmp_tbl, qpart, i)
        dbExecute(conn, buildParquetCopySQL(select_sql, target,
                                            order_cols = "file_row_number",
                                            row_group_size = row_group_size))
    }

    if (length(factor_cols)) {
        .restoreFactorColumns(list.files(tmp_dir, full.names = TRUE), src,
                              factor_cols, row_group_size)
    }

    dbExecute(conn, sprintf("DROP TABLE IF EXISTS %s", tmp_tbl))

    new_files <- sort(list.files(tmp_dir, full.names = TRUE))
    backup <- paste0(src, ".bak")
    if (!suppressWarnings(file.rename(src, backup))) {
        stop("failed to move aside '", src, "'; nothing was changed. ",
             "On Windows this happens when a reader still holds the file open")
    }

    copied <- suppressWarnings(file.copy(new_files, path, overwrite = TRUE))
    if (!all(copied)) {
        unlink(file.path(path, basename(new_files[copied])))
        if (!suppressWarnings(file.rename(backup, src))) {
            stop("failed to write the split parts into '", path,
                 "', and the original could not be restored; it is at '",
                 backup, "'")
        }
        stop("failed to write ", sum(!copied), " of ", length(copied),
             " split parts into '", path, "'; the original file is unchanged")
    }
    unlink(backup)

    invisible(sort(list.files(path, pattern = "^part-.*\\.parquet$",
                              full.names = TRUE)))
}
