#' DuckDBTable objects
#'
#' @description
#' The DuckDBTable class extends the \link[S4Vectors]{RectangularData-class} virtual
#' class for DuckDB tables by wrapping a tbl_duckdb_connection object.
#'
#' @details
#' The DuckDBTable class provides a way to define a DuckDB table as a
#' \link[S4Vectors]{RectangularData-class} object. It supports \emph{standard 2D API}
#' such as \code{dim()}, \code{nrow()}, \code{ncol()}, \code{dimnames()},
#' \code{x[i, j]}, \code{cbind()}, and \code{rbind()} (via \code{UNION ALL})
#' for tables keyed by row number (the default; see \code{keycols} below).
#' \code{rbind()} on a table with explicit, named \code{keycols} is not
#' supported, since row identity under a real key has no well-defined union
#' across tables. (\code{c()} is not currently wired to \code{bindROWS()} for
#' this class, unlike \code{rbind()}; use \code{rbind()}.)
#'
#' @section Options:
#' \describe{
#'   \item{\code{DuckDBDataFrame.max_values}}{
#'     The most values that a call that brings a table into R memory
#'     (\code{as.data.frame()}, \code{as.vector()} of a column, and the like)
#'     will collect, as a number of values: the rows times the columns that are
#'     read. Without the option it is a quarter of the memory that the session
#'     can use, as a number of doubles (see \code{\link{maxValues}}), and
#'     \code{5e8}, which is 4 GB of doubles, where that memory cannot be
#'     detected. A collection of more is refused before it runs, with an error
#'     of class \code{duckdbdataframe_too_large} that says how many values it
#'     would hold and how to reduce them: select fewer rows or columns, compute
#'     in DuckDB (an aggregate, or \code{head()}), or raise the limit.
#'     \code{Inf} turns the check off, and a value that is not a single number
#'     is an error. The option is read when the collection is made.
#'   }
#' }
#' See \code{\link{DuckDBConnection}} for the options of the DuckDB engine (memory,
#' threads, spill directory).
#'
#' @section Constructor:
#' \describe{
#'   \item{\code{DuckDBTable(conn, datacols = colnames(conn), keycols = NULL, dimtbls = NULL, type = NULL, collevels = NULL)}:}{
#'     Creates a DuckDBTable object.
#'     \describe{
#'       \item{\code{conn}}{
#'         Either a character vector containing the paths to parquet, csv, or
#'         gzipped csv data files; a string that defines a duckdb \code{read_*}
#'         data source; a DuckDBDataFrame object; or a tbl_duckdb_connection
#'         object.
#'       }
#'       \item{\code{datacols}}{
#'         Either a character vector of column names from \code{conn} or a
#'         named \code{expression} that will be evaluated in the context of
#'         \code{conn} that defines the data.
#'       }
#'       \item{\code{keycols}}{
#'         An optional character vector of column names from \code{conn} that
#'         will define the set of foreign keys in the underlying table, or a
#'         named list of character vectors where the names of the list define
#'         the foreign keys and the character vectors set the distinct values
#'         for those keys. If missing, a \code{row_number} column is created
#'         as an identifier.
#'       }
#'       \item{\code{dimtbls}}{
#'         Either NULL, a named \code{DataFrameList} object, or an environment
#'         containing a named \code{DataFrameList} \code{"dimtbls"} element that
#'         specifies the dimension tables associated with the \code{keycols}.
#'         The name of the list elements match the names of the \code{keycols}
#'         list. Additionally, the \code{DataFrame} objects have row names that
#'         match the distinct values of the corresponding \code{keycols} list
#'         element and columns that define partitions in the data table for
#'         efficient querying.
#'       }
#'       \item{\code{type}}{
#'         An optional named character vector where the names specify the
#'         column names and the values specify the column type; one of
#'         \code{"logical"}, \code{"integer"}, \code{"integer64"},
#'         \code{"double"}, or \code{"character"}.
#'       }
#'       \item{\code{collevels}}{
#'         An optional named list, keyed by data column name, that restores
#'         \code{factor} columns on materialization. Each element is a list with
#'         a character \code{levels} vector and a \code{TRUE}/\code{FALSE}
#'         \code{ordered} flag; columns not named are left unchanged. Primarily
#'         used by \code{readParquet()} to recover factors recorded in a
#'         product's schema.
#'       }
#'     }
#'   }
#' }
#'
#' @section Accessors:
#' In the code snippets below, \code{x} is a DuckDBTable object:
#' \describe{
#'   \item{\code{dim(x)}:}{
#'     Length two integer vector defined as \code{c(nrow(x), ncol(x))}.
#'   }
#'   \item{\code{nrow(x)}, \code{ncol(x)}:}{
#'     Get the number of rows and columns, respectively.
#'   }
#'   \item{\code{NROW(x)}, \code{NCOL(x)}:}{
#'     Same as \code{nrow(x)} and \code{ncol(x)}, respectively.
#'   }
#'   \item{\code{dimnames(x)}:}{
#'     Length two list of character vectors defined as
#'     \code{list(rownames(x), colnames(x))}.
#'   }
#'   \item{\code{rownames(x)}, \code{colnames(x)}:}{
#'     Get the names of the rows and columns, respectively.
#'   }
#'   \item{\code{coltypes(x)}, \code{coltypes(x) <- value}:}{
#'     Get or set the data type of the columns. Getter returns one of
#'     \code{"logical"}, \code{"integer"}, \code{"integer64"}, \code{"double"},
#'     \code{"character"}, \code{"factor"} (a \code{"character"} column with a
#'     recorded \code{collevels} entry; see \code{\link{DuckDBTable}}), or
#'     complex type strings like \code{"list<integer>"},
#'     \code{"array<numeric,128>"}, \code{"struct"}, \code{"map"}, \code{"blob"},
#'     or \code{"geometry"}. Setter accepts atomic types only (not
#'     \code{"factor"}; recasting a factor column's underlying type drops its
#'     \code{collevels} entry, per \code{coltypes<-}'s documented behavior).
#'     The value is one type for each column, or types named for some of the
#'     columns; any other value, such as a name that is not a column, is an error
#'     of class \code{duckdbdataframe_bad_coltypes}.
#'   }
#'   \item{\code{dimtbls(x, drop = TRUE)}, \code{dimtbls(x) <- value}:}{
#'     Get or set the list of dimension tables used to define partitions for
#'     efficient queries. If \code{drop = TRUE}, then it returns a named
#'     \code{DataFrameList} object, else it returns an environment containing
#'     a \code{dimtbls} named \code{DataFrameList} element.
#'   }
#' }
#'
#' @section Coercion:
#' \describe{
#'   \item{\code{as.data.frame(x)}:}{
#'     Coerces \code{x} to a data.frame.
#'   }
#' }
#'
#' @section Subsetting:
#' In the code snippets below, \code{x} is a DuckDBTable object:
#' \describe{
#'   \item{\code{x[i, j]}:}{
#'     Return a new DuckDBTable of the same class as \code{x} made of the
#'     selected rows and columns.
#'   }
#'   \item{\code{head(x, n = 6L)}:}{
#'     If \code{n} is non-negative, returns the first n rows of \code{x}.
#'     If \code{n} is negative, returns all but the last \code{abs(n)} rows of
#'     \code{x}.
#'   }
#'   \item{\code{tail(x, n = 6L)}:}{
#'     If \code{n} is non-negative, returns the last n rows of \code{x}.
#'     If \code{n} is negative, returns all but the first \code{abs(n)} rows of
#'     \code{x}.
#'   }
#' }
#'
#' @return
#' Objects of class \code{DuckDBTable} extend \link[S4Vectors]{RectangularData}.
#'
#' @author Patrick Aboyoun
#'
#' @examples
#' # Create a data.frame from the Titanic data
#' df <- do.call(expand.grid, c(dimnames(Titanic), stringsAsFactors = FALSE))
#' df$fate <- as.integer(Titanic[as.matrix(df)])
#'
#' # Write data to a parquet file
#' tf <- tempfile(fileext = ".parquet")
#' on.exit(unlink(tf))
#' arrow::write_parquet(df, tf)
#'
#' tbl <- DuckDBTable(tf, datacols = "fate", keycols = c("Class", "Sex", "Age", "Survived"))
#'
#' @aliases DuckDBTable-class
#'
#' @aliases dbconn,DuckDBTable-method
#' @aliases tblconn,DuckDBTable-method
#' @aliases keycols,DuckDBTable-method
#' @aliases has_row_number,DuckDBTable-method
#' @aliases nrow,DuckDBTable-method
#' @aliases ncol,DuckDBTable-method
#' @aliases rownames,DuckDBTable-method
#' @aliases colnames,DuckDBTable-method
#' @aliases colnames<-,DuckDBTable-method
#' @aliases coltypes
#' @aliases coltypes,DuckDBTable-method
#' @aliases coltypes<-
#' @aliases coltypes<-,DuckDBTable-method
#' @aliases dimtbls
#' @aliases dimtbls,DuckDBTable-method
#' @aliases dimtbls<-
#' @aliases dimtbls<-,DuckDBTable-method
#'
#' @aliases DuckDBTable
#'
#' @aliases all.equal.DuckDBTable
#'
#' @aliases [,DuckDBTable,ANY,ANY,ANY-method
#' @aliases extractROWS,DuckDBTable,ANY-method
#' @aliases extractCOLS,DuckDBTable-method
#' @aliases head,DuckDBTable-method
#' @aliases tail,DuckDBTable-method
#' @aliases subset,DuckDBTable-method
#'
#' @aliases bindROWS,DuckDBTable-method
#' @aliases bindCOLS,DuckDBTable-method
#'
#' @aliases as.data.frame,DuckDBTable-method
#' @aliases as.env,DuckDBTable-method
#'
#' @aliases show,DuckDBTable-method
#'
#' @seealso
#' \itemize{
#'   \item \code{\link{DuckDBTable-utils}} for the utilities
#'   \item \code{\link[S4Vectors]{RectangularData}} for the base class
#' }
#'
#' @include DuckDBConnection.R
#' @include keynames.R
#' @include tblconn.R
#'
#' @keywords classes methods
#'
#' @name DuckDBTable-class
NULL

#' @import methods BiocGenerics
setOldClass("tbl_duckdb_connection")

replaceSlots <- BiocGenerics:::replaceSlots

#' @rdname DuckDBDataFrame-internals
#' @export
#' @importFrom bit64 NA_integer64_
#' @importFrom dplyr n pull summarize
set_row_number <- function(conn) {
    c(NA_integer64_, - pull(summarize(conn, n = n())))
}

#' @export
#' @importClassesFrom BiocGenerics OutOfMemoryObject
#' @importClassesFrom IRanges DataFrameList
#' @importClassesFrom S4Vectors RectangularData
#' @importFrom IRanges DataFrameList
#' @importFrom stats setNames
setClass("DuckDBTable", contains = c("RectangularData", "OutOfMemoryObject"),
    slots = c(conn = "tbl_duckdb_connection", datacols = "expression", keycols = "list",
              dimtbls = "environment", collevels = "list"),
    prototype = prototype(conn = structure(list(),
                                           class = c("tbl_duckdb_connection", "tbl_dbi",
                                                     "tbl_sql", "tbl_lazy", "tbl")),
                          datacols = setNames(expression(), character()),
                          keycols = setNames(list(), character()),
                          collevels = setNames(list(), character()),
                          dimtbls = {
                            env <- new.env(parent = emptyenv())
                            env[["dimtbls"]] <- setNames(DataFrameList(), character())
                            lockEnvironment(env)
                            env
                          }))

### - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
### Accessors
###

#' @export
setMethod("dbconn", "DuckDBTable", function(x) x@conn$src$con)

#' @importFrom dbplyr lazy_select_query
#' @importFrom dplyr mutate
#' @importFrom rlang new_quosure
#' @importFrom stats setNames
#' @importFrom tibble tibble
.mutate_datacols <- function(conn, datacols) {
    lazy_query <- conn[["lazy_query"]]
    k <- length(datacols)
    if (k > 1L) {
        if (!inherits(lazy_query, "lazy_select_query")) {
            lazy_query <- lazy_select_query(lazy_query,
                                            select_operation = "select")
        }
        slist <- lazy_query[["select"]]

        sym <- vapply(as.list(datacols), function(y) {
            if (is.name(y)) as.character(y) else NA_character_
        }, character(1L), USE.NAMES = FALSE)
        same <- !is.na(sym) & sym == names(datacols) &
            names(datacols) %in% slist[["name"]]
        if (any(same)) {
            datacols <- datacols[!same]
            k <- length(datacols)
        }
        if (k == 0L) {
            return(conn)
        }

        # Create the tibble for the mutation
        env <- setNames(slist[["expr"]], slist[["name"]])
        expr <- lapply(unname(as.list(datacols)), function(y) {
            new_quosure(do.call(substitute, list(y, env)), emptyenv())
        })
        klist <- tibble(name = names(datacols),
                        expr = expr,
                        group_vars = rep.int(list(character()), k),
                        order_vars = rep.int(list(NULL), k),
                        frame = rep.int(list(NULL), k))

        # Combine the original select and mutate lists
        slist <- slist[!(slist[["name"]] %in% klist[["name"]]), ]
        slist <- rbind(slist, klist)
        lazy_query[["select"]] <- slist

        conn[["lazy_query"]] <- lazy_query
    } else {
        conn <- mutate(conn, !!!as.list(datacols))
    }

    # Return the updated connection
    conn
}

#' @importFrom dplyr select
#' @importFrom stats setNames
.select_tblconn <- function(conn, keycols, datacols) {
    dcols <- names(datacols)
    kcols <- names(keycols)

    shared <- intersect(dcols, kcols)
    if (length(shared) > 0L) {
        modified <- make.unique(c(dcols, kcols), sep = "_")
        names(kcols) <- tail(modified, length(kcols))
        kcols <- setNames(names(kcols), kcols)
        expr <- setNames(lapply(shared, as.name), kcols[shared])
        kcols <- unname(kcols)
        conn <- mutate(conn, !!!expr)
    }

    conn <- .mutate_datacols(conn, datacols)

    # Select datacols first, then keycols
    conn <- select(conn, all_of(c(dcols, kcols)))

    conn
}

# is.unsorted() compares an integer64 as a double. Values that are NaN as
# doubles (ordinary negative keys, and keys near the top of the type) then
# look sorted in either order, so a later step that assumes the order is
# wrong. Compare those keys in their own type.
.strictly_increasing_keys <- function(x) {
    if (length(x) <= 1L) {
        return(TRUE)
    }
    if (is.integer64(x)) {
        all(x[-1L] > x[-length(x)])
    } else {
        !is.unsorted(x, strictly = TRUE)
    }
}

# TRUE when keys are exactly first, first + 1, ... with no gap and no repeat.
# The position of each row is then (key - first + 1).
.consecutive_integers <- function(keys) {
    n_k <- length(keys)
    if (n_k == 0L || anyNA(keys)) {
        return(FALSE)
    }
    if (is.integer64(keys)) {
        if (n_k == 1L) {
            return(TRUE)
        }
        succ <- suppressWarnings(keys[-n_k] + 1)
        !anyNA(succ) && all(keys[-1L] == succ)
    } else if (is.integer(keys)) {
        !is.unsorted(keys, strictly = TRUE) &&
            isTRUE(as.numeric(keys[n_k]) - as.numeric(keys[1L]) == n_k - 1)
    } else {
        FALSE
    }
}

# Find contiguous integer ranges in an integer vector
# Returns a list of c(start, end) pairs, or NULL as soon as there would be more
# than 'max_ranges' of them (the caller falls back to another strategy, so the
# list of a scattered set of keys is never built).
.find_contiguous_ranges <- function(x, max_ranges = Inf) {
    # A missing key names no row and is not part of any run
    x <- x[!is.na(x)]
    if (length(x) == 0L) return(list())
    if (!.strictly_increasing_keys(x)) x <- sort(unique(x))
    if (length(x) == 1L) return(list(c(x, x)))

    # Find break points where values are not consecutive
    breaks <- which(x[-1L] != x[-length(x)] + 1)
    if (length(breaks) + 1L > max_ranges) return(NULL)
    starts <- c(1L, breaks + 1L)
    ends <- c(breaks, length(x))

    mapply(function(s, e) c(x[s], x[e]), starts, ends, SIMPLIFY = FALSE)
}

# Build a filter expression using BETWEEN for contiguous ranges
# More efficient than IN lists for DuckDB row group pruning
#' @importFrom DBI dbQuoteLiteral
#' @importFrom dplyr between sql
#' @importFrom bit64 is.integer64
.build_range_filter <- function(conn, col_name, ranges) {
    if (length(ranges) == 0L) return(NULL)

    col_sym <- as.name(col_name)
    db_con <- conn$src$con

    # integer64 bounds must be rendered as bare SQL integer literals
    quote_bound <- function(v) {
        if (is.integer64(v)) {
            sql(as.character(v))
        } else {
            dbQuoteLiteral(db_con, v)
        }
    }

    # Build OR'd BETWEEN expressions for each range
    exprs <- lapply(ranges, function(r) {
        left <- quote_bound(r[1L])
        right <- quote_bound(r[2L])
        if (r[1L] == r[2L]) {
            # Single value - use equality
            call("==", col_sym, left)
        } else {
            # Range - use between
            call("between", col_sym, left, right)
        }
    })

    # Combine with OR if multiple ranges
    if (length(exprs) == 1L) {
        exprs[[1L]]
    } else {
        Reduce(function(a, b) call("|", a, b), exprs)
    }
}

# Generate a table name that cannot collide across calls/packages: PID plus a
# tempfile()-derived unique suffix.
.next_temp_table_name <- function(prefix) {
    sprintf("%s_%d_%s", prefix, Sys.getpid(), basename(tempfile(pattern = "")))
}

# Register an in-memory key vector as a virtual DuckDB table for join-based
# filtering, returning a lazy tbl over it. Used for large key sets, where a
# semi-/anti-join is cheaper to compile and execute than a giant IN list.
#
# Repeated calls with the *same* (col_name, set) -- e.g. re-filtering the same
# large key subset across several tblconn() calls on one object -- reuse the
# same registered table (and its lazy table, which is not described again) via
# a content-keyed cache on the shared connection's .duckdb environment, rather
# than registering (and never unregistering) a fresh one every time;
# releaseDuckDBConn() clears the cache, since a name registered on a
# since-closed connection fails immediately if reused.
#' @importFrom dplyr tbl
#' @importFrom duckdb duckdb_register
#' @importFrom rlang hash
.register_key_table <- function(conn, col_name, set) {
    db_con <- conn$src$con
    cache_key <- paste0(col_name, ":",
                        hash(if (is.character(set)) sort(set, method = "radix") else sort(set)))
    cached <- .duckdb$key_table_cache[[cache_key]]
    if (is.null(cached) || !identical(cached$src$con, db_con)) {
        temp_name <- .next_temp_table_name(paste0("temp_filter_", col_name))
        temp_df <- data.frame(key = set)
        names(temp_df) <- col_name
        duckdb_register(db_con, temp_name, temp_df)
        cached <- tbl(db_con, temp_name)
        .duckdb$key_table_cache[[cache_key]] <- cached
    }
    cached
}

# A row-number-keyed table's actual row-number values are NOT always
# seq_len(nrow(x)): rownames()/the materialized row-number column PRESERVE
# original row positions across a numeric-index subset (matching base R's
# own data.frame indexing convention, e.g. x[c(8,6,3),] keeps rownames
# "8"/"6"/"3", not "1"/"2"/"3") -- only a logical-DuckDBColumn-filter subset
# renumbers to 1..N. .inject_vector()'s join key must always be the table's
# REAL current key values, read via rownames(), never assumed.
#
# A plain character-to-integer64 cache, keyed by content hash (mirroring
# .register_key_table()'s own cache), avoids each [[<-/replaceCOLS call on
# the same table holding its own separately-allocated copy of what is
# usually identical content call to call (duckdb_register() is zero-copy:
# it holds onto whatever object it is given for as long as the registration
# lives, i.e. the life of the session).
#' @importFrom bit64 as.integer64
#' @importFrom rlang hash
.canonical_row_number_values <- function(rn) {
    cache_key <- hash(rn)
    cached <- .duckdb$row_number_cache[[cache_key]]
    if (is.null(cached)) {
        cached <- as.integer64(rn)
        .duckdb$row_number_cache[[cache_key]] <- cached
    }
    cached
}

.currentKeyValues <- function(x) {
    if (has_row_number(x)) {
        return(.canonical_row_number_values(
            pull(select(x@conn, !!as.name(names(x@keycols))))))
    }
    keys <- x@keycols[[1L]]
    if (is.null(keys)) rownames(x) else unname(keys)
}

# Inject a plain in-memory vector as a new SQL column in 'conn', aligned by
# the table's own existing key column (its row-number column for a
# row-number-keyed table, or its single named keycol otherwise), via
# duckdb_register() + left_join(). Deliberately no size-gated literal
# embedding path the way .apply_key_filter() has: the real target use case
# (colData-sized tables) essentially never has few enough rows for that to
# matter, so it would only add bug surface (SQL literal type coercion, NA
# handling, scalar-recycling-in-SQL) for a path that would not run in
# practice.
#
# The registered temp table is intentionally never unregistered: the
# returned 'conn's lazy query plan references it by name, and it must
# survive for the entire remaining lifetime of whatever object is built from
# it (and everything derived from that, transitively) -- not just until this
# call returns, so neither a reg.finalizer() nor an eager-unregister-after-join
# would be safe here. This mirrors the same already-reviewed tradeoff shipped
# at DuckDBSpatial::.as_duckdb_table() and DuckDBArray::.duckdb_matmult_copy().
#' @importFrom dplyr left_join tbl
#' @importFrom duckdb duckdb_register
.inject_vector <- function(conn, key_col, key_values, value) {
    n <- length(key_values)
    if (length(value) == 1L) {
        value <- rep(value, n)
    } else if (length(value) != n) {
        stop("'value' must have length 1 or length(x)")
    }

    db_con <- conn$src$con
    temp_name <- .next_temp_table_name("temp_inject")
    # The joined-in value column gets its own guaranteed-unique name, never
    # the caller's eventual target column name directly: 'conn' may already
    # have a column by that name (replacing an existing column), and
    # duckdb/dbplyr would silently disambiguate the collision into
    # '<name>.x'/'<name>.y' rather than erroring, breaking a caller that
    # assumed the joined column kept the requested name. The caller is
    # expected to splice this returned column name into its own column-name
    # bookkeeping (e.g. via a 'datacols' expression), not rely on it matching
    # any particular final name.
    inject_col <- .next_temp_table_name("inject_col")
    temp_df <- setNames(data.frame(key_values, value), c(key_col, inject_col))
    duckdb_register(db_con, temp_name, temp_df)
    list(conn = left_join(conn, tbl(db_con, temp_name), by = key_col),
         col = inject_col)
}

# Above this many keys, filtering switches from an inline IN list to a temporary-
# table SEMI/ANTI JOIN: large inline IN lists dominate DuckDB's SQL compile time.
.KEY_FILTER_JOIN_THRESHOLD <- 256L

# Apply key filter using the best strategy based on set size.
# For large sets (see .KEY_FILTER_JOIN_THRESHOLD) a temp-table SEMI/ANTI JOIN is
# used instead of an IN list. NA-valued keys are handled explicitly: SQL
# 'x [NOT] IN (..., NULL)' evaluates to UNKNOWN (not TRUE/FALSE), which silently
# drops rows -- and for the complement a single NA in 'set' turns
# 'NOT IN (..., NULL)' into UNKNOWN for *every* row, wiping the result. We
# therefore never emit a NULL inside an IN list, and reproduce base-R `%in%`
# semantics for NA-valued keys.
#' @importFrom dplyr anti_join filter semi_join
#' @importFrom bit64 is.integer64
.apply_key_filter <- function(conn, col_name, set, complement = FALSE) {
    col_sym <- as.name(col_name)

    # is.na() (not anyNA()) so integer64's NA encoding is detected correctly.
    na <- is.na(set)
    set_has_na <- any(na)
    set <- set[!na]
    k <- length(set)

    if (complement) {
        # base R: `!(x %in% set)` is TRUE for an NA key iff NA is *not* in 'set'.
        if (k > .KEY_FILTER_JOIN_THRESHOLD) {
            # A hash anti-join keeps NA-keyed rows (NULL never matches), matching
            # the NA-not-in-set case; drop them explicitly when NA is in 'set'.
            conn <- anti_join(conn, .register_key_table(conn, col_name, set),
                              by = col_name)
            if (set_has_na) {
                conn <- filter(conn, !is.na(!!col_sym))
            }
        } else if (set_has_na) {
            conn <- filter(conn, !is.na(!!col_sym) & !(!!col_sym %in% set))
        } else {
            conn <- filter(conn, is.na(!!col_sym) | !(!!col_sym %in% set))
        }
    } else {
        # Membership: an NA-valued key is never selected by a value set.
        if (k > .KEY_FILTER_JOIN_THRESHOLD) {
            conn <- semi_join(conn, .register_key_table(conn, col_name, set),
                              by = col_name)
        } else {
            conn <- filter(conn, !!col_sym %in% set)
        }
    }

    conn
}

.isUnlabeledKey <- function(keycol) {
    length(keycol) > 0L && !is.null(names(keycol)) && all(is.na(names(keycol)))
}

.hasKeyLabels <- function(keycol) {
    !is.null(names(keycol)) && !.isUnlabeledKey(keycol)
}

# Map database keycol values to potentially aliased R rownames
#' @importFrom stats setNames
.map_keycol_names <- function(keycol, values, named = TRUE) {
    if (!.hasKeyLabels(keycol)) {
        values
    } else {
        res <- names(keycol)[bit64::match(values, unname(keycol))]
        if (named) {
            names(res) <- as.character(values)
        }
        res
    }
}

# The distinct values of a key column with the number of rows holding each.
#' @importFrom dplyr collect group_by n select summarize
.scan_keys <- function(conn, k) {
    key <- as.name(k)
    res <- collect(summarize(group_by(select(conn, !!key), !!key),
                             `__key_count__` = n(), .groups = "drop"))
    list(keys = res[[k]], n = res[["__key_count__"]])
}

# A key identifies a row, so it cannot be missing, and for a table with a single
# key column it cannot repeat. (With two or more key columns, as in an array, a
# value repeats along the other dimensions and only the combination is unique.)
.check_keys <- function(keys, k, single, counts = NULL) {
    nna <- sum(is.na(keys))
    if (nna > 0L) {
        stop("key column '", k, "' has ", nna, " missing value",
             if (nna > 1L) "s", ", but a key cannot be NA; remove those rows ",
             "from the source, or use no 'keycol' to number the rows instead",
             call. = FALSE)
    }
    if (single) {
        dup <- if (is.null(counts)) duplicated(keys) else (counts > 1L)
        if (any(dup)) {
            ex <- utils::head(unique(as.character(keys[dup])), 3L)
            stop("key column '", k, "' has repeated values (",
                 paste0("'", ex, "'", collapse = ", "),
                 if (sum(dup) > 3L) ", ...", "), but a key must identify one ",
                 "row; deduplicate the source, or use no 'keycol' to number ",
                 "the rows instead", call. = FALSE)
        }
    }
    invisible(keys)
}

# Determine if a stored key set and a query result's materialized names form a
# clean 1:1 correspondence (same multiset, no duplicates on either side)
.storedKeysBijective <- function(keys, nm) {
    !is.null(.storedKeyOrder(keys, nm))
}

# The positions in 'nm' of the stored 'keys' when the two are a clean 1:1
# correspondence, else NULL.
.storedKeyOrder <- function(keys, nm) {
    if (length(keys) != length(nm)) {
        return(NULL)
    }
    m <- match(keys, nm)
    if (all(tabulate(m, length(m)) == 1L)) m else NULL
}

.storedKeyOrderOf <- function(keycol, values, rnames = values) {
    if (.hasKeyLabels(keycol) ||
        !((is.character(keycol) && is.character(values)) ||
          ((is.integer(keycol) || is.integer64(keycol)) &&
           (is.integer(values) || is.integer64(values))))) {
        keys <- if (.hasKeyLabels(keycol)) names(keycol) else as.character(keycol)
        return(.storedKeyOrder(keys, rnames))
    }
    if (length(keycol) != length(values)) {
        return(NULL)
    }
    m <- bit64::match(unname(keycol), values)
    if (all(tabulate(m, length(m)) == 1L)) m else NULL
}

# Reorder a query-materialized, query-labeled result into an object's canonical
# (stored-key) row order WITHOUT relabelling.
.reindexByStoredKeys <- function(result, keys) {
    m <- .storedKeyOrder(keys, names(result))
    if (!is.null(m)) {
        # by position, not by name: indexing by name cannot find a "" key
        if (is.unsorted(m)) result[m] else result
    } else {
        result
    }
}

#' @importFrom dplyr filter
#' @importFrom bit64 is.integer64
.apply_member_filter <- function(conn, col_name, set) {
    conn <- .apply_key_filter(conn, col_name, set)
    if (is.integer(set) || is.integer64(set)) {
        set <- set[!is.na(set)]
        if (length(set) > 1L) {
            bounds <- .build_range_filter(conn, col_name, list(range(set)))
            conn <- filter(conn, !!bounds)
        }
    }
    conn
}

#' @importFrom dplyr filter
.filter_tblconn <- function(conn, keycols, dimtbls) {
    for (i in names(keycols)) {
        set <- unique(keycols[[i]])
        k <- length(set)

        # For integer keys, try to use BETWEEN predicates (enables row group pruning)
        range_filter <- NULL
        if ((is.integer(set) || is.integer64(set)) && k > 0L) {
            ranges <- .find_contiguous_ranges(
                set, min(max(10L, k / 10L), .KEY_FILTER_JOIN_THRESHOLD))
            # Use range predicates if they're more efficient than IN list.
            # Heuristic: use ranges if total range count is small relative to
            # set size, but that ratio alone has no absolute ceiling, and
            # .build_range_filter()'s Reduce(call("|", ...)) can then overflow
            # R's stack on a clustered (not random) subset with thousands of
            # ranges. Cap at .KEY_FILTER_JOIN_THRESHOLD too, falling back to
            # the join-based path instead.
            if (!is.null(ranges)) {
                range_filter <- .build_range_filter(conn, i, ranges)
            }
        }

        if (i %in% names(dimtbls)) {
            # Filter with dimension tables
            dimtbl <- dimtbls[[i]]
            comp <- setdiff(rownames(dimtbl) %||% seq_len(nrow(dimtbl)), set)
            ncomp <- length(comp)
            if (ncomp > 0L) {
                # Add the dimension table filters
                sectbl <- dimtbl[set, , drop = FALSE]
                for (j in colnames(sectbl)) {
                    part <- unique(sectbl[[j]])
                    comp2 <- setdiff(unique(dimtbl[[j]]), part)
                    ncomp2 <- length(comp2)
                    if (ncomp2 > 0L) {
                        if (ncomp2 >= length(part)) {
                            conn <- filter(conn, !!as.name(j) %in% part)
                        } else {
                            conn <- filter(conn, !(!!as.name(j) %in% comp2))
                        }
                    }
                }

                # Add the key filter
                if (!is.null(range_filter)) {
                    conn <- filter(conn, !!range_filter)
                } else if (ncomp >= k) {
                    conn <- .apply_member_filter(conn, i, set)
                } else {
                    conn <- .apply_key_filter(conn, i, comp, complement = TRUE)
                }
            }
        } else {
            # Filter without dimension tables
            if (!is.null(range_filter)) {
                conn <- filter(conn, !!range_filter)
            } else {
                conn <- .apply_member_filter(conn, i, set)
            }
        }
    }

    conn
}

#' @export
#' @importFrom dplyr collapse filter select
#' @importFrom S4Vectors isTRUEorFALSE
setMethod("tblconn", "DuckDBTable", function(x, select = TRUE, filter = TRUE) {
    if (!isTRUEorFALSE(filter)) {
        stop("'filter' must be TRUE or FALSE")
    }

    conn <- x@conn

    if (length(conn) > 0L) {
        if (filter && !has_row_number(x)) {
            if (.is_aggregated(conn)) {
                conn <- collapse(conn)
            }
            conn <- .filter_tblconn(conn, keycols = x@keycols, dimtbls = dimtbls(x))
        }

        if (select) {
            conn <- .select_tblconn(conn, keycols = x@keycols, datacols = x@datacols)
        }
    }

    conn
})

# Check if connection is already aggregated (has GROUP BY)
# A filter applied to it directly would be a HAVING clause
.is_aggregated <- function(conn) {
    lazy_query <- conn[["lazy_query"]]
    if (is.null(lazy_query)) {
        return(FALSE)
    }
    # Check if this is a grouped query (has group_by applied)
    inherits(lazy_query, "lazy_select_query") &&
        !is.null(lazy_query[["group_by"]]) &&
        length(lazy_query[["group_by"]]) > 0L
}

#' @rdname DuckDBDataFrame-internals
#' @export
setGeneric("keycols", function(x) standardGeneric("keycols"))

#' @export
setMethod("keycols", "DuckDBTable", function(x) x@keycols)

#' @rdname DuckDBDataFrame-internals
#' @export
setGeneric("has_row_number", function(x) standardGeneric("has_row_number"))

#' @export
#' @importFrom bit64 as.integer64 is.integer64
setMethod("has_row_number", "DuckDBTable", function(x) {
    if (length(x@keycols) == 1L) {
        key1 <- x@keycols[[1L]]
        is.integer64(key1) && (length(key1) == 2L) && is.na(key1[1L]) && (key1[2L] <= as.integer64(0L))
    } else {
        FALSE
    }
})

#' @export
setMethod("nkey", "DuckDBTable", function(x) {
    if (has_row_number(x)) 0L else length(x@keycols)
})

#' @export
setMethod("nkeydim", "DuckDBTable", function(x) {
    if (length(x@conn) == 0L) {
        0L
    } else if (has_row_number(x)) {
        abs(x@keycols[[1L]][2L])
    } else {
        lengths(x@keycols, use.names = FALSE)
    }
})

#' @export
#' @importFrom bit64 as.integer64
setMethod("nrow", "DuckDBTable", function(x) {
    nr <- prod(as.integer64(nkeydim(x)))
    if (nr <= as.integer64(.Machine$integer.max)) {
        as.integer(nr)
    } else {
        nr
    }
})

#' @export
setMethod("ncol", "DuckDBTable", function(x) length(x@datacols))

#' @export
setMethod("keynames", "DuckDBTable", function(x) {
    if (has_row_number(x)) character(0L) else names(x@keycols)
})

#' @export
#' @importFrom dplyr pull select
setMethod("keydimnames", "DuckDBTable", function(x) {
    if (has_row_number(x)) {
        list(as.character(pull(select(x@conn, !!as.name(names(x@keycols))))))
    } else {
        lapply(x@keycols, function(y) if (.hasKeyLabels(y)) names(y) else as.character(y))
    }
})

#' @export
setReplaceMethod("keydimnames", "DuckDBTable", function(x, value) {
    if (is.null(value)) {
        value <- lapply(x@keycols, function(y) NULL)
    } else if (!is.list(value)) {
        stop("'value' must be a list of vectors")
    }

    keycols <- x@keycols
    if (is.null(names(value))) {
        if (length(value) != length(keycols)) {
            stop("if 'value' is unnamed, then it must match length of 'keycols'")
        }
        names(value) <- names(keycols)
    }

    notkeys <- setdiff(names(value), names(keycols))
    if (length(notkeys)) {
        stop("the names of 'value' are the key columns of the object, ",
             .formatNames(names(keycols)), ", and ", .formatNames(notkeys),
             if (length(notkeys) == 1L) " is" else " are", " not one of them. ",
             "The names of the dimnames of a DuckDB object are its key columns, ",
             "and cannot be changed here", call. = FALSE)
    }
    for (i in names(value)) {
        if (!is.null(value[[i]])) {
            names(keycols[[i]]) <- value[[i]]
        }
    }

    replaceSlots(x, keycols = keycols, check = FALSE)
})

#' @export
setMethod("rownames", "DuckDBTable", function(x, do.NULL = TRUE, prefix = "row") {
    if (length(x@conn) == 0L) {
        NULL
    } else if (length(x@keycols) == 1L) {
        if (.isUnlabeledKey(x@keycols[[1L]])) NULL else keydimnames(x)[[1L]]
    } else {
        stop("rownames is not supported for multi-dimensional keys")
    }
})

#' @export
setMethod("colnames", "DuckDBTable", function(x, do.NULL = TRUE, prefix = "col") {
    names(x@datacols)
})

#' @export
setReplaceMethod("colnames", "DuckDBTable", function(x, value) {
    datacols <- x@datacols
    rename <- setNames(value, names(datacols))
    names(datacols) <- value
    collevels <- .sync_collevels(x@collevels, datacols, rename = rename)
    replaceSlots(x, datacols = datacols, collevels = collevels, check = FALSE)
})

### - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
### R-based type detection (for atomic types)
###

.duckdb_type_to_r <- function(duckdb_type) {
    type <- tolower(duckdb_type)
    if (grepl("^(list<.*>|struct[<(].*[>)]|map<.*,.*>)$", type)) {
        "list"
    } else if (grepl("^array<.*,\\d+>$", type)) {
        "matrix"
    } else if (grepl("^geometry(\\(.*\\))?$", type)) {
        "geometry"
    } else {
        switch(type,
               "boolean" = "logical",
               "tinyint" =,
               "smallint" =,
               "integer" =,
               "utinyint" =,
               "usmallint" = "integer",
               "uinteger" =,
               "bigint" =,
               "ubigint" = "integer64",
               "float" =,
               "double" =,
               "real" =,
               "decimal" =,
               "hugeint" =,
               "uhugeint" = "double",
               "varchar" =,
               "char" =,
               "bpchar" =,
               "text" =,
               "string" = "character",
               "date" = "Date",
               "timestamp" =,
               "timestamp with time zone" =,
               "timestamp_s" =,
               "timestamp_ms" =,
               "timestamp_ns" = "POSIXct",
               "time" =,
               "time with time zone" =,
               "interval" = "difftime",
               "uuid" = "character",
               "struct" =,
               "map" = "list",
               "blob" = "raw",
               "geometry_type" = "character",
               stop("unsupported DuckDB type: ", duckdb_type))
    }
}

# Warn once per construction when a column's DuckDB type maps to an R type that
# cannot represent it faithfully: 128-bit integers and wide decimals collapse to
# 'double'; unsigned 64-bit collapses to (signed) 'integer64'. Narrow integer and
# float widths are intentionally NOT warned: base R has no type to preserve them.
.warn_lossy_widetypes <- function(schema) {
    if (length(schema) == 0L) {
        return(invisible(NULL))
    }
    type <- toupper(schema)
    lossy <- character(0L)
    for (col in names(type)) {
        t <- type[[col]]
        if (grepl("^U?HUGEINT", t)) {
            lossy[[col]] <- "128-bit integer -> double"
        } else if (grepl("^UBIGINT", t)) {
            lossy[[col]] <- "unsigned 64-bit -> signed integer64"
        } else if (grepl("^DECIMAL", t)) {
            p <- suppressWarnings(as.integer(sub("^DECIMAL\\((\\d+).*", "\\1", t)))
            if (is.na(p)) p <- 18L  # bare DECIMAL defaults to DECIMAL(18,3)
            if (p > 15L) {
                lossy[[col]] <- sprintf("DECIMAL(%d) -> double", p)
            }
        }
    }
    if (length(lossy) > 0L) {
        warning(sprintf("possible precision loss reading column(s): %s",
                        paste(sprintf("'%s' (%s)", names(lossy), unlist(lossy)),
                              collapse = ", ")),
                call. = FALSE)
    }
    invisible(NULL)
}

### - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
### Schema-based type detection (for complex types)
###

# Max entries kept in .duckdb$schema_cache (see DuckDBConnection.R). A
# handful of live DuckDBTable/DuckDBDataFrame shapes are typically in play
# within one session (the base table plus a few filtered/selected/cast
# views derived from it), so this gives comfortable headroom without
# turning the linear identical() scan below into its own cost center.
.SCHEMA_CACHE_SIZE <- 16L

# Linear identical()-keyed lookup/insert against .duckdb$schema_cache,
# mirroring .register_key_table()'s cache below but checked via identical()
# on the raw (conn, datacols) inputs rather than a hash-string key (see
# the comment on .duckdb$schema_cache in DuckDBConnection.R for why a hash
# key does not avoid the cost this cache exists to avoid).
.lookup_schema_cache <- function(conn, datacols) {
    entries <- .duckdb$schema_cache$entries
    for (i in seq_along(entries)) {
        entry <- entries[[i]]
        if (identical(entry$datacols, datacols) && identical(entry$conn, conn)) {
            if (i > 1L) {
                .duckdb$schema_cache$entries <- c(entries[i], entries[-i])
            }
            return(entry$schema)
        }
    }
    nms <- names(datacols)
    if (length(nms) == 0L || anyDuplicated(nms)) {
        return(NULL)
    }
    for (i in seq_along(entries)) {
        entry <- entries[[i]]
        if (all(nms %in% names(entry$schema)) && !anyDuplicated(names(entry$datacols)) &&
            identical(entry$datacols[nms], datacols) && identical(entry$conn, conn)) {
            return(entry$schema[nms])
        }
    }
    NULL
}

.store_schema_cache <- function(conn, datacols, schema) {
    entries <- c(list(list(conn = conn, datacols = datacols, schema = schema)),
                .duckdb$schema_cache$entries)
    if (length(entries) > .SCHEMA_CACHE_SIZE) {
        entries <- entries[seq_len(.SCHEMA_CACHE_SIZE)]
    }
    .duckdb$schema_cache$entries <- entries
}

#' @importFrom DBI dbGetQuery
#' @importFrom dbplyr sql_render
#' @importFrom dplyr select
.get_duckdb_schema <- function(conn, datacols) {
    if (!inherits(conn, "tbl_duckdb_connection")) {
        return(character(0L))
    }

    cached <- .lookup_schema_cache(conn, datacols)
    if (!is.null(cached)) {
        return(cached)
    }

    schema <- tryCatch({
        mutated <- .mutate_datacols(conn, datacols)
        mutated <- select(mutated, all_of(names(datacols)))
        sql <- sql_render(mutated)

        db_conn <- mutated$src$con
        described <- dbGetQuery(db_conn, sprintf("DESCRIBE (%s)", sql))
        setNames(described$column_type, described$column_name)
    }, error = function(e) {
        character(0L)
    })

    .store_schema_cache(conn, datacols, schema)
    schema
}

.duckdb_element_type <- function(type) {
    type <- tolower(type)
    if (grepl("^array<", type)) {
        sub("^array<([^,]+),.*>$", "\\1", type)
    } else if (grepl("^list<", type)) {
        sub("^list<(.*)>$", "\\1", type)
    } else if (grepl("\\[\\d+\\]$", type)) {
        sub("\\[\\d+\\]$", "", type)
    } else if (grepl("\\[any\\]$", type)) {
        sub("\\[any\\]$", "", type)
    } else if (grepl("\\[\\]$", type)) {
        sub("\\[\\]$", "", type)
    } else if (grepl("\\[.*\\]$", type)) {
        sub("\\[.*\\]$", "", type)
    } else {
        type
    }
}

.duckdb_container_type <- function(type) {
    if (is.null(type) || is.na(type)) {
        NA_character_ # trigger R-based inspection
    } else {
        type <- tolower(gsub("\\s+", " ", trimws(type)))
        if (grepl("\\[\\]$", type)) {
            element_type <- .duckdb_element_type(type)
            sprintf("list<%s>", element_type)
        } else if (grepl("\\[\\d+\\]$", type)) {
            element_type <- .duckdb_element_type(type)
            array_size <- sub(".*\\[(\\d+)\\]$", "\\1", type)
            sprintf("array<%s,%s>", element_type, array_size)
        } else if (grepl("\\[any\\]$", type)) {
            element_type <- .duckdb_element_type(type)
            sprintf("array<%s,0>", element_type)
        } else if (grepl("^geometry(\\(.*\\))?$", type)) {
            "geometry"
        } else if (grepl("^map\\(", type)) {
            "map"
        } else if (grepl("^struct\\(", type)) {
            "struct"
        } else {
            tolower(trimws(sub("\\(.*\\)$", "", type)))
        }
    }
}

#' @importFrom DBI dbQuoteIdentifier
#' @importFrom dplyr collect distinct mutate select
#' @importFrom dplyr sql
.zeroWidthExpr <- function(type = "DOUBLE") {
    sql(sprintf("CAST(list_value() AS %s[])", toupper(type)))
}

.zeroWidthType <- function(expr) {
    if (!inherits(expr, "sql")) {
        return(NA_character_)
    }
    pattern <- "^CAST\\(list_value\\(\\) AS (DOUBLE|FLOAT|REAL|DECIMAL)\\[\\]\\)$"
    if (grepl(pattern, as.character(expr))) sub(pattern, "\\1", as.character(expr)) else NA_character_
}

.get_array_length <- function(conn, datacols) {
    if (!inherits(conn, "tbl_duckdb_connection") || length(datacols) != 1L) {
        return(NA_integer_)
    }
    tryCatch({
        col <- list(len = call("len", datacols[[1L]]))
        conn <- head(distinct(select(mutate(conn, !!!col), as.name("len"))), 2L)
        result <- collect(conn)
        lengths <- result[["len"]]
        if (length(lengths) == 1L) {
            as.integer(lengths)
        } else {
            NA_integer_
        }
    }, error = function(e) {
        NA_integer_
    })
}

.checkColtypesValue <- function(x, value) {
    bad <- function(msg) .stopClassed("duckdbdataframe_bad_coltypes", msg)
    if (!is.character(value) || anyNA(value)) {
        bad("'value' must be a character vector of column types")
    }
    nms <- names(value)
    if (is.null(nms)) {
        if (length(value) != length(x@datacols)) {
            bad(sprintf("an unnamed 'value' needs one type for each of the %d columns, not %d",
                        length(x@datacols), length(value)))
        }
    } else {
        unknown <- setdiff(nms, names(x@datacols))
        if (length(unknown)) {
            bad(paste0("'value' names no such column: ",
                       paste(sQuote(unknown, FALSE), collapse = ", ")))
        }
        if (anyDuplicated(nms)) {
            bad("'value' names a column more than once")
        }
    }
    invisible(NULL)
}

.cast_cols <- function(datacols, value) {
    if (is.null(names(value)) && (length(value) == length(datacols))) {
        names(value) <- names(datacols)
    }
    for (j in names(value)) {
        cast <- switch(value[j],
                       logical = "as.logical",
                       integer = "as.integer",
                       integer64 = "as.integer64",
                       double = "as.double",
                       character = "as.character",
                       stop("'type' must be one of 'logical', 'integer', 'integer64', 'double', or 'character'"))
        datacols[[j]] <- call(cast, datacols[[j]])
    }
    datacols
}

#' @export
setGeneric("coltypes", function(x) standardGeneric("coltypes"))

#' @export
setMethod("coltypes", "DuckDBTable", function(x) {
    schema <- .get_duckdb_schema(x@conn, x@datacols)
    types <- setNames(rep.int("raw", length(x@datacols)), names(x@datacols))
    for (col in names(x@datacols)) {
        type <- if (col %in% names(schema)) schema[[col]]
        if (!is.null(type) && !is.na(type)) {
            type <- .duckdb_container_type(type)
            if (!is.na(type)) {
                types[col] <- .duckdb_type_to_r(type)
            }
        }
    }
    factors <- intersect(names(x@collevels), names(types)[types == "character"])
    types[factors] <- "factor"
    types
})

#' @export
setGeneric("coltypes<-", function(x, value) standardGeneric("coltypes<-"))

#' @export
setReplaceMethod("coltypes", "DuckDBTable", function(x, value) {
    .checkColtypesValue(x, value)
    datacols <- .cast_cols(x@datacols, value)
    # A recast column is no longer a factor: drop any recorded levels for it.
    changed <- names(value)
    if (is.null(changed) && (length(value) == length(x@datacols))) {
        changed <- names(x@datacols)
    }
    collevels <- x@collevels[setdiff(names(x@collevels), changed)]
    replaceSlots(x, datacols = datacols, collevels = collevels, check = FALSE)
})

#' @importClassesFrom IRanges DataFrameList
#' @importFrom IRanges DataFrameList
.create_dimtbls <- function(x) {
    if (!is.environment(x)) {
        value <- x
        x <- new.env(parent = emptyenv())
        x[["dimtbls"]] <- value
    }
    if (length(x[["dimtbls"]]) == 0L) {
        x[["dimtbls"]] <- setNames(DataFrameList(), character())
    } else if (!is(x[["dimtbls"]], "DataFrameList")) {
        x[["dimtbls"]] <- as(x[["dimtbls"]], "DataFrameList")
    }
    if (!bindingIsLocked("dimtbls", x)) {
        x[["dimtbls"]] <- x[["dimtbls"]][nrows(x[["dimtbls"]]) > 0L]
        lockEnvironment(x, bindings = TRUE)
    }
    x
}

#' @export
setGeneric("dimtbls", function(x, drop = TRUE) standardGeneric("dimtbls"))

#' @export
setMethod("dimtbls", "DuckDBTable", function(x, drop = TRUE) {
    if (drop) {
        x@dimtbls[["dimtbls"]]
    } else {
        x@dimtbls
    }
})

#' @export
setGeneric("dimtbls<-", function(x, value) standardGeneric("dimtbls<-"))

#' @export
setReplaceMethod("dimtbls", "DuckDBTable", function(x, value) {
    replaceSlots(x, dimtbls = .create_dimtbls(value), check = FALSE)
})

### - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
### Validity
###

#' @importFrom S4Vectors setValidity2
setValidity2("DuckDBTable", function(x) {
    msg <- NULL

    if (is.null(names(x@keycols))) {
        msg <- c(msg, "'keycols' slot must be a named list")
    }
    if (!all(names(x@keycols) %in% colnames(x@conn))) {
        msg <- c(msg, "all names in 'keycols' slot must match column names in 'conn'")
    }
    for (i in seq_along(x@keycols)) {
        if (!is.atomic(x@keycols[[i]])) {
            msg <- c(msg, "all elements in 'keycols' slot must be atomic")
            break
        }
    }

    if (!exists("dimtbls", x@dimtbls) || !is(dimtbls(x), "DataFrameList")) {
        msg <- c(msg, "'dimtbls' slot must be an environment with a 'dimtbls' DataFrameList element")
    } else {
        if (is.null(names(dimtbls(x)))) {
            msg <- c(msg, "'dimtbls' must contain a 'dimtbls' named DataFrameList element")
        }
        if (!all(names(dimtbls(x)) %in% names(x@keycols))) {
            msg <- c(msg, "all names in 'dimtbls' must match names in 'keycols' slot")
        }
    }

    if (is.null(names(x@datacols))) {
        msg <- c(msg, "'datacols' slot must be a named expression")
    }

    if (length(x@collevels) > 0L) {
        if (is.null(names(x@collevels)) ||
            !all(names(x@collevels) %in% names(x@datacols))) {
            msg <- c(msg, "'collevels' slot must be a named list keyed by 'datacols' names")
        }
        for (i in seq_along(x@collevels)) {
            entry <- x@collevels[[i]]
            if (!is.list(entry) || !is.character(entry[["levels"]]) ||
                !isTRUEorFALSE(entry[["ordered"]])) {
                msg <- c(msg, "each 'collevels' entry must be list(levels = <character>, ordered = <TRUE/FALSE>)")
                break
            }
        }
    }

    msg %||% TRUE
})

### - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
### Factor level bookkeeping
###

# Coerce a user/reader-supplied 'collevels' into the canonical sparse form: a
# named list keyed by datacol name, each entry list(levels=<character>,
# ordered=<TRUE/FALSE>). Entries not naming a current datacol are dropped, as are
# NULL/empty entries (a missing key means "not a factor").
.normalize_collevels <- function(datacols, collevels) {
    if (is.null(collevels) || length(collevels) == 0L) {
        return(setNames(list(), character()))
    }
    collevels <- collevels[intersect(names(collevels), names(datacols))]
    keep <- vapply(collevels, function(entry) {
        is.list(entry) && length(entry[["levels"]]) > 0L
    }, logical(1L))
    collevels <- collevels[keep]
    lapply(collevels, function(entry) {
        list(levels = as.character(entry[["levels"]]),
             ordered = isTRUE(entry[["ordered"]]))
    })
}

# Keep 'collevels' in sync with a (possibly renamed/subset) 'datacols' after a
# structural column operation: retain only entries whose column survives. When
# 'rename' is supplied (old -> new names), the entries are re-keyed accordingly.
.sync_collevels <- function(collevels, datacols, rename = NULL) {
    if (length(collevels) == 0L) {
        return(collevels)
    }
    if (!is.null(rename)) {
        hit <- names(collevels) %in% names(rename)
        names(collevels)[hit] <- rename[names(collevels)[hit]]
    }
    collevels[intersect(names(collevels), names(datacols))]
}

# Restore factor columns of a just-collected data.frame from 'collevels'. Gated
# on the collected column being physically 'character': a factor column that has
# been cast/transformed materializes as a non-character type and is left as-is.
.apply_collevels <- function(df, collevels) {
    for (col in intersect(names(collevels), names(df))) {
        if (is.character(df[[col]])) {
            entry <- collevels[[col]]
            df[[col]] <- factor(df[[col]], levels = entry[["levels"]],
                                ordered = entry[["ordered"]])
        }
    }
    df
}

### - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
### Constructor
###

.escapeGlob <- function(x) {
    gsub("([*?[])", "[\\1]", x)
}

.wrapFile <- function(x, read, hive = NULL) {
    x <- sprintf("'%s'", escapeSQLPath(x))
    if (length(x) > 1L) {
        x <- sprintf("[%s]", paste(x, collapse = ", "))
    }
    if (!is.null(hive)) {
        x <- sprintf("%s, hive_partitioning = %s", x, if (hive) "true" else "false")
    }
    sprintf("%s(%s)", read, x)
}

.squeezeSlashes <- function(x) gsub("(?<!:)/+", "/", x, perl = TRUE)

.hivePartitioned <- function(files, root) {
    root <- sub("/+$", "", .squeezeSlashes(root))
    dirs <- .squeezeSlashes(dirname(files))
    inside <- grepl("=", substring(dirs, nchar(root) + 1L), fixed = TRUE)
    if (all(inside)) TRUE else if (!any(inside)) FALSE else NULL
}

.commonDir <- function(files) {
    parts <- strsplit(dirname(files), "/", fixed = TRUE)
    common <- character()
    for (i in seq_len(min(lengths(parts)))) {
        at <- unique(vapply(parts, `[[`, "", i))
        if (length(at) != 1L) break
        common <- c(common, at)
    }
    paste(common, collapse = "/")
}

.explicitHive <- function(x) {
    if (any(grepl("[*?[]", x) & !file.exists(x))) {
        return(NULL)
    }
    .hivePartitioned(x, .commonDir(x))
}

.INCOMPLETE_MARKER <- "_INCOMPLETE"

.literalIfFile <- function(x) {
    exists <- file.exists(x) & !dir.exists(x)
    x[exists] <- .escapeGlob(x[exists])
    x
}

.isParquetName <- function(x) {
    grepl(paste0("(?i)\\.(", paste(.PARQUET_EXTENSIONS, collapse = "|"), ")$"), x)
}

.stopIncomplete <- function(x) {
    stop("'", x, "' is marked incomplete: '", .INCOMPLETE_MARKER,
         "' is present, so the resource was still being written. ",
         "Re-run the writer, or delete the marker if the write is ",
         "known to have completed.")
}

#' @importFrom DBI dbGetQuery
.remoteParquetFiles <- function(x) {
    conn <- acquireDuckDBConn()
    configureCloud(conn)
    x <- sub("/+$", "", x)
    listed <- dbGetQuery(conn,
                         sprintf("SELECT file FROM glob('%s')",
                                 escapeSQLPath(file.path(.escapeGlob(x), "**"))))[["file"]]
    squeeze <- function(u) gsub("(?<!:)/+", "/", u, perl = TRUE)
    if (any(squeeze(listed) == squeeze(file.path(x, .INCOMPLETE_MARKER)))) {
        .stopIncomplete(x)
    }
    files <- sort(enc2utf8(listed[.isParquetName(listed)]), method = "radix")
    if (!length(files)) {
        .stopMissing(x, "has no Parquet files")
    }
    files
}

#' The SQL source of a Parquet resource
#'
#' The table expression that \code{DuckDBTable()} reads for a path, so that code
#' outside the class can query a resource with its own SQL (counts, minima and
#' maxima of a column) without building a table.
#'
#' @param path A Parquet file, a directory of Parquet parts, or a remote path.
#'     A directory marked as incomplete, a directory without Parquet files and a
#'     path that does not exist stop with an error, as they do in
#'     \code{DuckDBTable()}.
#' @return A character string that DuckDB reads as a table expression (a
#'     \code{read_parquet(...)} call for Parquet), to put after \code{FROM}. It
#'     is SQL text for one query on one connection, not a stable value to store.
#' @seealso \code{\link{buildParquetCopySQL}} for the writing side.
#' @export
parquetSource <- function(path) .wrapConn(path)

#' @importFrom S4Vectors isSingleString
.wrapConn <- function(x) {
    # A local dataset directory can itself be named "data.parquet".
    local_dir <- isSingleString(x) && !.isRemotePath(x) && dir.exists(x)
    if (!local_dir && all(grepl("(?i)\\.(csv|tsv)(\\.gz)?$", x))) {
        hive <- .explicitHive(x)
        x <- .wrapFile(.literalIfFile(x), "read_csv", hive)
    } else if (!local_dir && all(.isParquetName(x))) {
        hive <- .explicitHive(x)
        x <- .wrapFile(.literalIfFile(x), "read_parquet", hive)
    } else if (isSingleString(x) && .isRemotePath(x)) {
            files <- .remoteParquetFiles(x)
            x <- .wrapFile(.escapeGlob(files), "read_parquet", .hivePartitioned(files, x))
    } else if (local_dir) {
            if (file.exists(file.path(x, .INCOMPLETE_MARKER))) {
                .stopIncomplete(x)
            }
            files <- parquetPartFiles(x)
            if (length(files)) {
                hive <- .hivePartitioned(files, x)
                pattern <- if (grepl("\\", x, fixed = TRUE)) .escapeGlob(files) else .partGlob(x, files)
                x <- .wrapFile(pattern, "read_parquet", hive)
            } else {
                .stopMissing(x, "has no Parquet files")
            }
    } else if (isSingleString(x) && grepl("[/\\\\]", x) && !file.exists(x)) {
        .stopMissing(x, "does not exist")
    }
    x
}

.stopMixedLayout <- function(path, arrow_cols, duckdb_cols) {
    files <- if (length(path) == 1L && dir.exists(path)) parquetPartFiles(path) else character()
    rel <- substring(files, nchar(path) + 2L)
    partitioned <- grepl("=", dirname(rel), fixed = TRUE)
    stray <- if (any(partitioned) && !all(partitioned)) rel[!partitioned] else character()
    .stopClassed("duckdbdataframe_mixed_layout", sprintf(
        paste0("DuckDB could not open '%s': its files do not share one layout, so the ",
               "columns that they have are not the same for every file (%s)%s"),
        paste(path, collapse = "', '"),
        paste(setdiff(arrow_cols, duckdb_cols), collapse = ", "),
        if (length(stray))
            paste0(". These files are not in a partition directory, and the others are: ",
                   paste(sprintf("'%s'", head(stray, 5L)), collapse = ", "),
                   if (length(stray) > 5L) ", ...")
        else ""),
        files = stray)
}

.stopMissing <- function(path, why) {
    .stopClassed("duckdbdataframe_missing",
                 sprintf("DuckDB could not open '%s': it %s", path, why))
}

#' @export
#' @importClassesFrom IRanges DataFrameList
#' @importFrom arrow open_dataset
#' @importFrom DBI dbQuoteIdentifier
#' @importFrom dplyr distinct mutate pull row_number select sql tbl
#' @importFrom IRanges DataFrameList
#' @importFrom S4Vectors new2
#' @importFrom stats setNames
DuckDBTable <-
function(conn, datacols = colnames(conn), keycols = NULL, dimtbls = NULL, type = NULL,
         collevels = NULL) {
    # Acquire the connection if it is a string
    actual <- NULL
    cols <- NULL
    if (is.character(conn)) {
        path <- conn
        if (!(isSingleString(path) && .isRemotePath(path))) {
            actual <- try(colnames(open_dataset(path)), silent = TRUE)
        }
        if (inherits(actual, "try-error")) {
            actual <- NULL
        }
        what <- sprintf("open '%s'", redactSecrets(paste(path, collapse = "', '")))
        cols <- .withDuckDBError({
            src <- .wrapConn(path)
            if (isSingleString(src) && grepl("^read_(parquet|csv)\\(", src)) {
                src <- sql(paste0("FROM ", src))
            }
            conn <- tbl(acquireDuckDBConn(), src)
            colnames(conn)
        }, what)
    } else if (is(conn, "DuckDBTable")) {
        conn <- conn@conn
    } else if (!inherits(conn, "tbl_duckdb_connection")) {
        stop("'conn' must be a 'tbl_duckdb_connection' object")
    }

    # DuckDB table connection can change column names
    if (is.null(cols)) {
        cols <- colnames(conn)
    }
    cols <- setNames(cols, cols)
    if (!is.null(actual)) {
        if (length(actual) > length(cols)) {
            .stopMixedLayout(path, actual, cols)
        }
        if (k <- length(cols) - length(actual)) {
            actual <- c(actual, tail(cols, k))
        }
        cols <- setNames(cols, actual)
    }

    if (missing(datacols)) {
        datacols <- as.expression(lapply(cols, as.name))
    }

    # Ensure 'datacols' is a named expression
    if (length(datacols) == 0L) {
        datacols <- setNames(expression(), character())
    } else {
        if (is.character(datacols)) {
            datacols <- lapply(cols[datacols], as.name)
            if (!is.null(type)) {
                if (is.null(names(type)) || length(setdiff(names(type), names(datacols)))) {
                    stop("all names in 'type' must have a corresponding name in 'datacols'")
                }
                datacols <- .cast_cols(datacols, type)
            }
        }
        datacols <- as.expression(datacols)
        if (is.null(names(datacols))) {
            stop("'datacols' must be a named expression")
        }
    }

    # Warn on lossy wide-type -> R conversions (128-bit / unsigned 64-bit / wide
    # decimal), reusing the schema fetched just below.
    full_schema <- toupper(.get_duckdb_schema(conn, datacols))
    .warn_lossy_widetypes(full_schema)

    # An integer of 8 or 16 bits is an R integer, and DuckDB computes with it in
    # its own width, so u8 * 2L overflowed at 128. They are 32-bit integers here.
    narrow <- names(full_schema)[full_schema %in% c("TINYINT", "SMALLINT", "UTINYINT", "USMALLINT")]
    for (col in narrow) {
        conn <- mutate(conn, !!!as.list(datacols[col]))
        cast <- sql(sprintf("CAST(%s AS INTEGER)", dbQuoteIdentifier(conn$src$con, col)))
        conn <- mutate(conn, !!!setNames(list(cast), col))
        datacols[[col]] <- as.name(col)
    }

    # Cast fixed-length LIST[] to ARRAY[] for embeddings
    schema <- full_schema
    pattern <- "^(DOUBLE|FLOAT|REAL|DECIMAL)\\[\\]$"
    schema <- schema[grepl(pattern, schema)]
    for (col in names(schema)) {
        len <- .get_array_length(conn, datacols[col])
        if (!is.na(len) && len == 0L) {
            datacols[[col]] <- .zeroWidthExpr(sub(pattern, "\\1", schema[[col]]))
        } else if (!is.na(len)) {
            conn <- mutate(conn, !!!as.list(datacols[col]))
            type <- sub(pattern, "\\1", schema[[col]])
            cast <- sql(sprintf("CAST(%s AS %s)",
                                dbQuoteIdentifier(conn$src$con, col),
                                sprintf("%s[%d]", type, len)))
            cast <- setNames(list(cast), col)
            conn <- mutate(conn, !!!cast)
            datacols[[col]] <- as.name(col)
        }
    }

    # Ensure 'keycols' is a named list of vectors
    if (length(keycols) == 0L) {
        keycols <- freshName(colnames(conn), "row_number")
        keycols <- setNames(list(call("row_number")), keycols)
        conn <- mutate(conn, !!!keycols)
        keycols[[1L]] <- set_row_number(conn)
    } else {
        if (is.character(keycols)) {
            keycols <- unname(cols[keycols])
            keycols <- setNames(vector("list", length(keycols)), keycols)
        }
        if (!is.list(keycols) || is.null(names(keycols))) {
            stop("'keycols' must be a character vector or a named list of vectors")
        }
        single <- (length(keycols) == 1L)
        for (k in names(keycols)) {
            derived <- is.null(keycols[[k]])
            if (derived) {
                scan <- .scan_keys(conn, k)
                keycols[[k]] <- scan$keys
                .check_keys(scan$keys, k, single = single, counts = scan$n)
            } else {
                .check_keys(keycols[[k]], k, single = single)
            }
            if (!is.character(keycols[[k]])) {
                keycols[[k]] <- sort(keycols[[k]])
            } else if (derived) {
                # a key read from the database has no order of its own (DISTINCT
                # emits it in a hash order that changes with the thread count),
                # so it is put in C-locale order, which is also DuckDB's ORDER BY
                keycols[[k]] <- sort(keycols[[k]], method = "radix")
            }
        }
    }
    dimtbls <- .create_dimtbls(dimtbls)
    collevels <- .normalize_collevels(datacols, collevels)

    new2("DuckDBTable", conn = conn, datacols = datacols, keycols = keycols,
         dimtbls = dimtbls, collevels = collevels, check = FALSE)
}

### - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
### Comparison
###

#' @exportS3Method base::all.equal
all.equal.DuckDBTable <- function(target, current, check.datacols = FALSE, ...) {
    if (!is(current, "DuckDBTable")) {
        return("current is not a DuckDBTable")
    }
    target <- as(target, "DuckDBTable")
    current <- as(current, "DuckDBTable")
    if (!check.datacols) {
        target <- target[, integer()]
        current <- current[, integer()]
    }
    callGeneric(unclass(target), unclass(current), ...)
}

### - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
### Subsetting
###

# Helper function to recompute row_number after filtering
# This is needed because ROW_NUMBER() is computed before WHERE clauses in SQL,
# so after filtering, we need to reassign row numbers 1..N to the remaining rows
#' @importFrom dplyr select mutate
.recompute_row_number <- function(conn, keycol_name) {
    # Get all column names except the row_number keycol
    all_cols <- colnames(conn)
    data_cols <- setdiff(all_cols, keycol_name)

    # Select only data columns (dropping old row_number)
    select_exprs <- lapply(data_cols, as.name)
    conn <- select(conn, !!!select_exprs)

    # Add fresh row_number
    rownum_mutate <- setNames(list(call("row_number")), keycol_name)
    conn <- mutate(conn, !!!rownum_mutate)

    conn
}

# A numeric 'i' on a row_number-keyed table is a vector of row POSITIONS, as for
# a data.frame, while the key column keeps the original row numbers so that
# rownames() are preserved. The two coincide only while the keys are still
# exactly 1..n; after an earlier subset, positions are mapped to keys by rank.
# Keep the rows whose column 'col_name' is one of the positions 'pos' (increasing
# and unique). A few runs of consecutive positions are a few BETWEEN tests, and
# a few positions an IN list. Many scattered positions (the hits of an overlap
# query, say) are a table of them joined to the query: as an IN list each of
# them is a literal in the SQL of this query and of every query built on it,
# which is slow to write and to parse each time the result is used.
#' @importFrom bit64 as.integer64
#' @importFrom dplyr filter semi_join
.keep_positions <- function(conn, col_name, pos) {
    ranges <- .find_contiguous_ranges(pos, .KEY_FILTER_JOIN_THRESHOLD)
    if (length(ranges) > 0L) {
        return(filter(conn, !!.build_range_filter(conn, col_name, ranges)))
    }
    if (length(pos) > .KEY_FILTER_JOIN_THRESHOLD) {
        pos <- if (max(pos) <= .Machine$integer.max) as.integer(pos) else as.integer64(pos)
        return(semi_join(conn, .register_key_table(conn, col_name, pos), by = col_name))
    }
    filter(conn, !!call("%in%", as.name(col_name), as.integer64(pos)))
}

#' @importFrom dbplyr window_order
#' @importFrom dplyr all_of collect filter mutate n select summarize
#' @importFrom stats setNames
.filter_row_positions <- function(conn, keycol_name, pos) {
    key <- as.name(keycol_name)
    aggr <- list(n = call("n"), top = call("max", key, na.rm = TRUE))
    stats <- collect(summarize(conn, !!!aggr))
    if (isTRUE(stats[["n"]] == stats[["top"]])) {
        return(.keep_positions(conn, keycol_name, pos))
    }
    pos_name <- freshName(colnames(conn), "__position__")
    conn <- window_order(conn, !!key)
    conn <- mutate(conn, !!!setNames(list(call("row_number")), pos_name))
    conn <- .keep_positions(conn, pos_name, pos)
    conn <- select(conn, -all_of(pos_name))
    # window_order() persists and would reorder later row_number() calls
    window_order(conn)
}

# The row positions that a numeric, logical or character 'i' selects, as the
# subscript of a DataFrame would, with the cases a lazy table cannot honor made
# explicit. A lazy table is a view: it keeps or drops rows (and, when it has
# names, lists them in another order), but it cannot repeat a row, and a table
# numbered by row has no way to reorder.
#' @importFrom S4Vectors normalizeSingleBracketSubscript Rle
.row_positions <- function(sub, x, k) {
    keyed <- !has_row_number(x)
    # 'i' addresses one key dimension: the rows of a table, but only the rows of
    # one margin of an array (a table with two or more key columns), so its
    # extent is the number of keys in that dimension and not nrow(x)
    nr <- if (keyed) as.numeric(length(x@keycols[[k]])) else as.numeric(nrow(x))
    if (is.logical(sub)) {
        if (anyNA(sub) || !(length(sub) %in% c(1L, nr))) {
            stop("a logical 'i' must have no NAs and length 1 or nrow(x)")
        }
        pos <- which(rep_len(sub, nr))
    } else if (is.numeric(sub)) {
        if (!is.null(dim(sub))) {
            stop("'i' must be a vector, not a matrix")
        }
        pos <- as.integer(normalizeSingleBracketSubscript(sub, Rle(0L, nr)))
    } else if (is.character(sub)) {
        if (!keyed) {
            stop("unsupported 'i' for row subsetting with row_number: it has ",
                 "no row names, so use a numeric or logical 'i'")
        }
        kk <- x@keycols[[k]]
        if (.hasKeyLabels(kk)) {
            pos <- match(sub, names(kk))
        } else if (is.integer(kk) || is.integer64(kk)) {
            ik <- suppressWarnings(
                if (is.integer64(kk)) as.integer64(sub) else as.integer(sub))
            ik[!is.na(ik) & as.character(ik) != sub] <- NA
            pos <- bit64::match(ik, unname(kk))
        } else {
            pos <- match(sub, kk)
        }
        if (anyNA(pos)) {
            stop("subscript contains invalid names: ",
                 paste0("'", utils::head(sub[is.na(pos)], 3L), "'",
                        collapse = ", "))
        }
    } else {
        stop("unsupported 'i' for row subsetting: it must be numeric, ",
             "logical or character")
    }
    if (anyDuplicated(pos)) {
        stop("a lazy table cannot repeat rows, so 'i' must not select a row ",
             "more than once; use as.data.frame(x)[i, ] to repeat rows in memory")
    }
    if (!keyed && is.unsorted(pos)) {
        stop("a lazy table numbered by row can only select rows in their ",
             "original order, so 'i' must be increasing; give the table a ",
             "'keycol' to select rows in another order, or use ",
             "as.data.frame(x)[i, ]")
    }
    pos
}

#' @importClassesFrom S4Vectors NSBS
#' @importFrom bit64 as.integer64
#' @importFrom dplyr distinct filter pull select
.subset_DuckDBTable <- function(x, i, j, ..., drop = TRUE) {
    conn <- x@conn
    datacols <- x@datacols
    collevels <- x@collevels
    if (!missing(j)) {
        datacols <- datacols[j]
        collevels <- .sync_collevels(collevels, datacols)
    }

    keycols <- x@keycols
    if (!missing(i)) {
        if (!is.list(i) || is.null(names(i))) {
            stop("'i' must be a named list")
        }
        for (k in intersect(names(keycols), names(i))) {
            sub <- i[[k]]
            if (is(sub, "NSBS")) {
                sub <- as.integer(sub)
            }
            if (is.atomic(sub)) {
                pos <- .row_positions(sub, x, k)
                if (has_row_number(x)) {
                    conn <- .filter_row_positions(conn, k, pos)
                    keycols[[1L]] <- c(NA_integer64_, -as.integer64(length(pos)))
                } else {
                    keycols[[k]] <- keycols[[k]][pos]
                }
            } else if (is(sub, "DuckDBColumn") &&
                       is.logical(as.vector(head(sub, 0L))) &&
                       isTRUE(all.equal(as(x, "DuckDBTable"), sub@table))) {
                keep <- sub@table@datacols[[1L]]
                conn <- filter(conn, !!keep)
                if (has_row_number(x)) {
                    # Recompute row_number after filtering so indices are 1..N
                    # instead of the original row numbers from before filtering
                    conn <- .recompute_row_number(conn, k)
                    keycols[[1L]] <- set_row_number(conn)
                } else {
                    for (kname in names(keycols)) {
                        kdnames <- pull(distinct(select(conn, !!as.name(kname))))
                        # keep the order the keys already have: DISTINCT gives
                        # a hash order, and it also reaches keys that are not
                        # in this subset, which an intersection leaves out
                        keycols[[kname]] <-
                            keycols[[kname]][keycols[[kname]] %in% kdnames]
                    }
                }
            } else {
                stop("unsupported 'i' for row subsetting")
            }
        }
    }

    replaceSlots(x, conn = conn, datacols = datacols, keycols = keycols,
                 collevels = collevels, ..., check = FALSE)
}

#' @export
setMethod("[", "DuckDBTable", .subset_DuckDBTable)

#' @export
#' @importFrom S4Vectors extractROWS
#' @importFrom stats setNames
setMethod("extractROWS", "DuckDBTable", function(x, i) {
    if (missing(i)) {
        return(x)
    }
    i <- setNames(list(i), names(x@keycols))
    .subset_DuckDBTable(x, i = i)
})

#' @export
#' @importFrom stats setNames
#' @importFrom S4Vectors extractCOLS mcols normalizeSingleBracketSubscript
setMethod("extractCOLS", "DuckDBTable", function(x, i) {
    if (missing(i)) {
        return(x)
    }
    xstub <- setNames(seq_along(x), names(x))
    i <- normalizeSingleBracketSubscript(i, xstub)
    if (anyDuplicated(i)) {
        stop("cannot extract duplicate columns in a DuckDBDataFrame")
    }
    mc <- extractROWS(mcols(x), i)
    .subset_DuckDBTable(x, j = i, elementMetadata = mc)
})

.head_conn <- function(x, n) {
    conn <- head(x@conn, n)
    keycols <- x@keycols
    keycols[[1L]] <- if (is.finite(n) && n >= 0) {
        c(NA_integer64_, -min(as.integer64(n), -keycols[[1L]][2L]))
    } else {
        set_row_number(conn)
    }
    replaceSlots(x, conn = conn, keycols = keycols, check = FALSE)
}

#' @export
#' @importFrom S4Vectors head isSingleNumber
setMethod("head", "DuckDBTable", function(x, n = 6L, ...) {
    if (!isSingleNumber(n)) {
        stop("'n' must be a single number")
    }
    if (has_row_number(x)) {
        return(.head_conn(x, n))
    }
    n <- as.integer(n)
    nr <- nrow(x)
    if (n < 0) {
        n <- max(0L, nr + n)
    }
    if (n > nr) {
        x
    } else {
        extractROWS(x, seq_len(n))
    }
})

#' @export
#' @importFrom S4Vectors isSingleNumber tail
setMethod("tail", "DuckDBTable", function(x, n = 6L, ...) {
    if (!isSingleNumber(n)) {
        stop("'n' must be a single number")
    }
    if ((n > 0L) && has_row_number(x)) {
        stop("tail requires a keycols to be efficient")
    }
    n <- as.integer(n)
    nr <- nrow(x)
    if (n < 0) {
        n <- max(0L, nr + n)
    }
    if (n > nr) {
        x
    } else {
        extractROWS(x, (nr + 1L) - rev(seq_len(n)))
    }
})

### - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
### Binding
###

#' @importFrom dbplyr lazy_select_query
.as_union_branch <- function(conn) {
    if (is.null(conn$lazy_query$limit)) {
        return(conn)
    }
    conn$lazy_query <- lazy_select_query(conn$lazy_query,
                                         select_operation = "select")
    conn
}

#' @export
#' @importFrom S4Vectors classNameForDisplay bindROWS
#' @importFrom dbplyr bind_queries
#' @importFrom dplyr mutate select
#' @importFrom stats setNames
setMethod("bindROWS", "DuckDBTable",
function(x, objects = list(), use.names = TRUE, ignore.mcols = FALSE, check = TRUE) {
    if (!exists("bind_queries", where = asNamespace("dbplyr"), mode = "function")) {
        stop("binding rows requires dbplyr >= 2.6.0 (for 'bind_queries()'); ",
             "please update the 'dbplyr' package")
    }

    tables <- c(list(x), objects)
    for (obj in tables) {
        if (!is(obj, "DuckDBTable")) {
            stop("all objects must be of class 'DuckDBTable'")
        }
        if (!has_row_number(obj)) {
            stop(sprintf("binding rows to a %s with explicit 'keycols' (%s) is not supported",
                         classNameForDisplay(obj), paste(names(obj@keycols), collapse = ", ")))
        }
    }

    # Resolve each side's pending 'datacols' transformations via tblconn(),
    # then drop its own row-number keycol column before unioning
    tbls <- lapply(tables, function(obj) {
        .as_union_branch(select(tblconn(obj), !!!lapply(names(obj@datacols), as.name)))
    })
    conn <- do.call(bind_queries, tbls)

    cols <- colnames(conn)
    datacols <- as.expression(lapply(setNames(cols, cols), as.name))

    # Name the new keycol the way the constructor does, so it can't collide
    # with a real (possibly NULL-filled) column name.
    keycol_name <- tail(make.unique(c(cols, names(x@keycols)), sep = "_"), 1L)
    conn <- mutate(conn, !!!setNames(list(call("row_number")), keycol_name))
    nrows <- sum(vapply(tables, function(obj) -as.numeric(obj@keycols[[1L]][2L]), 0))
    keycols <- setNames(list(c(NA_integer64_, -as.integer64(nrows))), keycol_name)

    # A shared column name must be a factor with the SAME 'collevels' entry
    # (or not a factor at all) in every table that supplies it
    collevels <- x@collevels
    for (obj in tables[-1L]) {
        for (nm in names(obj@datacols)) {
            if (nm %in% names(collevels)) {
                if (!identical(collevels[[nm]], obj@collevels[[nm]])) {
                    stop("cannot bind rows: column '", nm, "' is recorded with ",
                         "different (or absent) factor levels across tables; ",
                         "use 'coltypes<-' to make 'collevels' for '", nm,
                         "' consistent before binding")
                }
            } else if (nm %in% names(obj@collevels)) {
                collevels[[nm]] <- obj@collevels[[nm]]
            }
        }
    }
    collevels <- .normalize_collevels(datacols, collevels)

    replaceSlots(x, conn = conn, datacols = datacols, keycols = keycols,
                 collevels = collevels, check = FALSE)
})

#' @export
#' @importFrom S4Vectors bindCOLS
setMethod("bindCOLS", "DuckDBTable",
function(x, objects = list(), use.names = TRUE, ignore.mcols = FALSE, check = TRUE) {
    datacols <- x@datacols
    sources <- list(x)

    for (i in seq_along(objects)) {
        obj <- objects[[i]]
        if (!is(obj, "DuckDBTable")) {
            stop("all objects must be of class 'DuckDBTable'")
        }
        if (!isTRUE(all.equal(x, obj))) {
            stop("all objects must share a compatible 'DuckDBTable' structure")
        }
        newname <- names(objects)[i]
        if (!is.null(newname) && nzchar(newname)) {
            if (ncol(obj) > 1L) {
                colnames(obj) <- paste(newname, colnames(obj), sep = "_")
            }
            colnames(obj) <- newname
        }
        datacols <- c(datacols, obj@datacols)
        sources <- c(sources, list(obj))
    }
    names(datacols) <- make.unique(names(datacols), sep = "_")

    # Re-key factor levels onto the final (uniquified) names, positionally so
    # duplicate source names are handled correctly.
    pos_levels <- unlist(lapply(sources, function(s) {
        lapply(names(s@datacols), function(nm) s@collevels[[nm]])
    }), recursive = FALSE)
    names(pos_levels) <- names(datacols)
    collevels <- pos_levels[!vapply(pos_levels, is.null, logical(1L))]

    replaceSlots(x, datacols = datacols, collevels = collevels, check = FALSE)
})

### - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
### Coercion
###

#' @export
setMethod("as.data.frame", "DuckDBTable",
function(x, row.names = NULL, optional = FALSE, ..., limit.rows = TRUE) {
    datacols <- as.list(x@datacols)
    if (length(x@conn) == 0L) {
        df <- lapply(datacols, function(j) NULL)
        class(df) <- "data.frame"
        attr(df, "row.names") <- integer()
    } else {
        conn <- tblconn(x)

        if (limit.rows) {
            n <- as.integer(min(nrow(x), .Machine$integer.max - 1L))
            .checkCollectSize(x, n)
            # one row more than the keys allow, to find a key combination that
            # repeats: cutting the rows at 'n' would drop the others unseen
            conn <- head(conn, n = n + 1L)
        }

        df <- .withDuckDBError(as.data.frame(conn, optional = TRUE), "read the values")
        if (limit.rows && nrow(df) > n && as.numeric(nrow(x)) <= .Machine$integer.max) {
            .stopClassed("duckdbdataframe_duplicate_keys", sprintf(
                paste0("the table has more than %s rows, and its keys (%s) allow %s, ",
                       "so a combination of keys names more than one row. A table has to ",
                       "have one row for each combination of its keys. Reading the first ",
                       "%s rows would drop the others, so it stops. Add a key that tells the ",
                       "rows of a combination apart, or aggregate them first."),
                format(n, big.mark = ",", scientific = FALSE),
                paste(keynames(x), collapse = ", "),
                format(n, big.mark = ",", scientific = FALSE),
                format(n, big.mark = ",", scientific = FALSE)))
        }
    }

    df
})

#' @export
#' @importFrom S4Vectors as.env
setMethod("as.env", "DuckDBTable",
function(x, enclos = parent.frame(2), tform = identity) {
    S4Vectors:::makeEnvForNames(x, colnames(x), enclos, tform)
})

### - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
### Display
###

#' @export
#' @importFrom S4Vectors classNameForDisplay
setMethod("show", "DuckDBTable", function(object) {
    if (nkey(object) == 0L) {
        cat(sprintf("%s object\n", classNameForDisplay(object)))
    } else {
        cat(sprintf("%s object with key (%s)\n",
                    classNameForDisplay(object),
                    paste(keynames(object), collapse = ", ")))
    }
    if (length(object@conn) > 0L) {
        print(object@conn)
        expr <- deparse(object@datacols,
                        width.cutoff = getOption("width", 60L) - 6L)
        expr <- sub("^[ \t\r\n]+", "      ", sub("\\)", "",
                    sub("^expression\\(", "", expr)))
        cat(sprintf("cols: %s\n", paste(expr, collapse = "\n")))
    }
    invisible(NULL)
})
