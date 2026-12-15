.duckdb <- new.env()
.duckdb$drv <- NULL
# Content-keyed cache of the lazy tables over registered key-filter temp tables
# (see .register_key_table() in DuckDBTable-class.R); must be invalidated
# whenever the connection itself is released, since a registration on a
# since-closed connection fails immediately and confusingly if reused on a new
# one.
.duckdb$key_table_cache <- new.env()
# Cache of canonical seq_len(n) vectors reused by .inject_vector() (see
# .canonical_row_numbers() in DuckDBTable-class.R). Unlike key_table_cache
# above, this holds plain R vectors with no connection-specific state, so it
# does not need to be invalidated by releaseDuckDBConn().
.duckdb$row_number_cache <- new.env()
# Small LRU of .get_duckdb_schema() results (see DuckDBTable-class.R), keyed
# on the raw (conn, datacols) inputs and checked via identical(), not a hash
# digest: most of that function's cost is building the dplyr/dbplyr query
# object to render into SQL (see its own comments), so a hash key would
# still pay for the same construction it exists to avoid. identical()
# short-circuits instead, since 'conn' and 'datacols' are typically either
# literally the same object across repeated calls (same environment/SEXP,
# compared by reference) or cheaply distinguishable. A content-keyed env
# (key_table_cache's pattern) doesn't fit for the same reason: computing a
# lookup key would require the same expensive construction. Schema values
# are tied to a specific connection's lazy-query object, so this is reset on
# releaseDuckDBConn() like key_table_cache, not kept like row_number_cache.
.duckdb$schema_cache <- new.env()
.duckdb$schema_cache$entries <- list()

#' @importFrom DBI dbDisconnect
reg.finalizer(.duckdb, function(env) {
    releaseDuckDBConn()
}, onexit = TRUE)

#' Acquire and Release the DuckDB Connection
#'
#' Acquire and Release the DuckDB connection used by the
#' \pkg{BiocDuckDB} package.
#'
#' @param conn A \code{duckdb_connection} object.
#' @param extension A character string naming a DuckDB extension (e.g.
#'   \code{"spatial"}).
#' @param optional If \code{TRUE}, an extension that is unknown to the build or
#'   cannot be installed (permission / network) produces a warning and is
#'   skipped rather than an error. Defaults to \code{FALSE}.
#'
#' @return
#' \code{acquireDuckDBConn} returns a cached \code{duckdb_connection} object.
#' \code{releaseDuckDBConn} returns \code{NULL}, invisibly.
#' \code{loadExtension} installs (if needed) and loads \code{extension} on
#' \code{conn}, returning the load status invisibly.
#' \code{configureOutOfCore} applies out-of-core engine settings (buffer-pool
#' memory limit, worker threads, spill directory, insertion-order preservation)
#' to \code{conn} from R options or environment variables, returning \code{NULL}
#' invisibly.
#'
#' @author Patrick Aboyoun
#'
#' @details
#' \code{acquireDuckDBConn} will add a \code{duckdb_connection} object to
#' the \pkg{BiocDuckDB} package cache.
#' \code{releaseDuckDBConn} will remove the \code{duckdb_connection} object
#' from that cache.
#' \code{loadExtension} installs and loads a DuckDB extension on the shared
#' connection; it is used by companion packages (e.g. \pkg{DuckDBSpatial}) to
#' ensure their required extension (\code{"spatial"}) is available.
#'
#' \code{configureOutOfCore} is called automatically by \code{acquireDuckDBConn}
#' when the shared connection is first created, and again the next time that the
#' connection is asked for after one of these options or variables changed, so
#' \code{options(DuckDBDataFrame.memory_limit = "8GB")} takes effect without a
#' call. A setting that DuckDB refuses once it is in use (a new spill directory
#' after a spill) is a warning of class \code{duckdbdataframe_config_warning}.
#' Each setting is read from an R option first, then an environment variable,
#' and left at the DuckDB default when neither is set:
#' \tabular{lll}{
#'   \strong{Setting} \tab \strong{Option} \tab \strong{Environment variable}
#'   \cr memory limit \tab \code{DuckDBDataFrame.memory_limit} \tab
#'   \code{BIOCDUCKDB_MEMORY_LIMIT} \cr threads \tab
#'   \code{DuckDBDataFrame.threads} \tab \code{BIOCDUCKDB_THREADS} \cr spill
#'   directory \tab \code{DuckDBDataFrame.temp_directory} \tab
#'   \code{BIOCDUCKDB_TEMP_DIRECTORY} \cr preserve insertion order \tab\
#'   \code{DuckDBDataFrame.preserve_insertion_order} \tab
#'   \code{BIOCDUCKDB_PRESERVE_INSERTION_ORDER} \cr
#' }
#' Setting \code{memory_limit} (e.g. \code{"16GB"} or \code{"80\%"}) and
#' \code{temp_directory} guards against the OS killing the process before DuckDB
#' can spill a large aggregation/sort/join; \code{preserve_insertion_order =
#' FALSE} avoids buffering a whole result to preserve row order on a Tahoe-scale
#' export where order is not significant.
#'
#' The spill \code{temp_directory} is always set and created (recursively): when
#' neither the option nor the environment variable is given it is a
#' \code{DuckDBDataFrame-spill} subdirectory of \code{$SLURM_TMPDIR}, the
#' node-local scratch that SLURM allocates to a job, when that is set, and
#' otherwise a \code{temp} subdirectory of
#' \code{R_user_dir("DuckDBDataFrame", "cache")}. Both are preferred to DuckDB's
#' default under the R session tempdir, which on batch schedulers (e.g. SLURM's
#' per-job \code{/tmp}) can be small or cleaned mid-session and make a spill
#' fail to create its directory, and the second is under the home directory,
#' which can have a quota that a large spill exceeds: point
#' \code{BIOCDUCKDB_TEMP_DIRECTORY} at roomy scratch for large out-of-core
#' sorts. A directory is made private to the user and is used only if it is a
#' directory, can be written, and belongs to the user; a directory that is not
#' usable is a warning and the next one is tried.
#'
#' The \code{memory_limit} likewise gets a package default when unset: 80\% of
#' the most-restrictive detected ceiling -- an explicit SLURM allocation
#' (\code{SLURM_MEM_PER_NODE}, or \code{SLURM_MEM_PER_CPU} times
#' \code{SLURM_CPUS_ON_NODE}), the cgroup limit (v2 \code{memory.max} then v1
#' \code{memory.limit_in_bytes}, read from the job's own cgroup resolved via
#' \code{/proc/self/cgroup} before the mount root), then physical RAM. DuckDB's own default is 80\%
#' of *physical* RAM, which ignores a SLURM / cgroup cap and can over-commit
#' (near-OOM on the first large scan); the detected default keeps a big
#' aggregation spilling within the job's allocation. When nothing can be detected
#' (e.g. macOS) DuckDB's default is left in place.
#'
#' \code{threads} is likewise defaulted when unset: the most-restrictive detected
#' CPU allocation -- a SLURM allocation (\code{SLURM_CPUS_PER_TASK}, or
#' \code{SLURM_CPUS_ON_NODE}) then the cgroup CFS quota (v2 \code{cpu.max}, v1
#' \code{cpu.cfs_quota_us}/\code{cpu.cfs_period_us}, read from the job's own
#' cgroup subpath before the mount root). DuckDB otherwise defaults to
#' hardware concurrency, which ignores a SLURM/cgroup cpuset and over-subscribes
#' on a shared node (each extra thread also carries working memory against the
#' memory cap). When no allocation is detected, DuckDB's default is left in place.
#'
#' @examples
#' releaseDuckDBConn()
#' conn <- acquireDuckDBConn()
#' identical(conn, acquireDuckDBConn())
#' releaseDuckDBConn()
#' releaseDuckDBConn()
#'
#' @aliases acquireDuckDBConn
#' @aliases releaseDuckDBConn
#' @aliases loadExtension
#' @aliases configureOutOfCore
#'
#' @keywords IO
#'
#' @name DuckDBConnection
NULL

#' @export
#' @rdname DuckDBConnection
#' @importFrom DBI dbExecute dbGetQuery
loadExtension <- function(conn, extension, optional = FALSE) {
    qry <-
      sprintf("SELECT * FROM duckdb_extensions() WHERE extension_name = '%s';",
              extension)
    tbl <- dbGetQuery(conn, qry)
    if (nrow(tbl) == 0L) {
        if (optional) {
            warning(sprintf("Optional extension '%s' is unknown to this DuckDB build; skipping.",
                            extension), call. = FALSE)
            return(invisible(0L))
        }
        stop(sprintf("Extension '%s' not found in DuckDB.", extension))
    }
    if (!tbl[["installed"]]) {
        installed <- tryCatch({
            dbExecute(conn, sprintf("INSTALL '%s';", extension))
            TRUE
        }, error = function(e) {
            err_msg <- conditionMessage(e)
            is_perm <- grepl("Permission denied|read-only|Failed to create directory",
                             err_msg, ignore.case = TRUE)
            is_net <- grepl("SSL|certificate|TLS|Failed to download|network|timeout",
                            err_msg, ignore.case = TRUE)
            if (optional && (is_perm || is_net)) {
                warning(sprintf(
                    "Could not install optional '%s' extension; some functionality may be limited.\nDetails: %s",
                    extension, err_msg), call. = FALSE)
                return(FALSE)
            }
            if (is_perm) {
                stop(sprintf(
                    "Failed to install '%s' extension: the DuckDB extension directory is not writable.\nSet the DUCKDB_EXTENSION_DIRECTORY environment variable to a writable path\n(e.g. '~/.duckdb/extensions') and retry.\n\nDetails: %s",
                    extension, err_msg), call. = FALSE)
            }
            if (is_net) {
                stop(sprintf(
                    "Failed to install '%s' extension: could not reach the extension repository.\nInstall it from a host with network access, or manually download it from\nhttp://extensions.duckdb.org into the DuckDB extension directory.\n\nDetails: %s",
                    extension, err_msg), call. = FALSE)
            }
            stop(e)
        })
        if (!isTRUE(installed)) {
            return(invisible(0L))
        }
    }
    status <- 0L
    tbl_final <- dbGetQuery(conn, qry)
    if (!tbl_final[["loaded"]]) {
        status <- dbExecute(conn, sprintf("LOAD '%s';", extension))
    }
    invisible(status)
}

#' @importFrom DBI dbExecute dbGetQuery
loadInstalledExtensions <- function(conn, extensions) {
    installed <- tryCatch(
        dbGetQuery(conn,
                   "SELECT extension_name FROM duckdb_extensions() WHERE installed"),
        error = function(e) NULL)
    if (is.null(installed)) {
        return(invisible(NULL))
    }
    for (ext in intersect(extensions, installed$extension_name)) {
        try(dbExecute(conn, sprintf("LOAD %s;", ext)), silent = TRUE)
    }
    invisible(NULL)
}

#' @importFrom DBI dbExecute
.setDuckDBOption <- function(conn, name, value, quote = TRUE, secret = FALSE) {
    value <- as.character(value)
    sql <- sprintf("SET %s = %s;", name,
                   if (quote) sprintf("'%s'", gsub("'", "''", value, fixed = TRUE)) else value)
    tryCatch({
        dbExecute(conn, sql)
        invisible(TRUE)
    }, error = function(e) {
        what <- if (secret) sprintf("the setting '%s'", name)
                else sprintf("the setting '%s' = '%s'", name, value)
        .warnClassed("duckdbdataframe_config_warning",
                     sprintf("DuckDB did not apply %s: %s", what,
                             .duckdbErrorSummary(e)$message))
        invisible(FALSE)
    })
}

#' @importFrom DBI dbExecute dbGetQuery
configureExtensionAutoloading <- function(conn) {
    try(dbExecute(conn, "SET autoinstall_known_extensions = true;"), silent = TRUE)
    try(dbExecute(conn, "SET autoload_known_extensions = true;"), silent = TRUE)
    repo <- Sys.getenv("BIOCDUCKDB_EXTENSION_REPOSITORY",
                       unset = Sys.getenv("DUCKDB_EXTENSION_REPOSITORY", unset = ""))
    if (nzchar(repo)) {
        # autoinstall_extension_repository covers autoloading;
        # custom_extension_repository covers explicit INSTALL, which is what
        # loadExtension() runs
        for (setting in c("autoinstall_extension_repository",
                          "custom_extension_repository")) {
            .setDuckDBOption(conn, setting, repo)
        }
    }
    loadInstalledExtensions(conn, c("spatial", "httpfs"))
    invisible(NULL)
}

#' @importFrom DBI dbExecute
#' @importFrom tools R_user_dir
setExtensionDirectory <- function(conn) {
    ext_dir <- Sys.getenv("DUCKDB_EXTENSION_DIRECTORY", unset = "")
    if (!nzchar(ext_dir)) {
        ext_dir <- R_user_dir("DuckDBDataFrame", which = "cache")
    }
    dir.create(ext_dir, recursive = TRUE, showWarnings = FALSE)
    .setDuckDBOption(conn, "extension_directory", ext_dir)
    invisible(ext_dir)
}

.outOfCoreSetting <- function(option, envvar) {
    val <- getOption(option, default = NULL)
    if (!is.null(val)) {
        return(as.character(val))
    }
    env_val <- Sys.getenv(envvar, unset = "")
    if (nzchar(env_val)) {
        return(env_val)
    }
    NULL
}

# Memory ceiling (bytes) from an explicit SLURM allocation: per-node memory if
# set, else per-CPU memory times the CPUs on this node. NULL when unset.
.slurmMemoryBytes <- function() {
    mb <- suppressWarnings(as.numeric(Sys.getenv("SLURM_MEM_PER_NODE", "")))
    if (!is.na(mb) && mb > 0) {
        return(mb * 2^20)
    }
    pc <- suppressWarnings(as.numeric(Sys.getenv("SLURM_MEM_PER_CPU", "")))
    nc <- suppressWarnings(as.numeric(Sys.getenv("SLURM_CPUS_ON_NODE", "")))
    if (!is.na(pc) && pc > 0 && !is.na(nc) && nc > 0) {
        return(pc * nc * 2^20)
    }
    NULL
}

# Ordered candidate cgroup directories for a controller, most specific first
.cgroupDirs <- function(controller,
                        proc_cgroup = "/proc/self/cgroup",
                        root = "/sys/fs/cgroup") {
    dirs <- character(0)
    lines <- if (file.exists(proc_cgroup)) {
        tryCatch(readLines(proc_cgroup, warn = FALSE), error = function(e) character())
    } else {
        character(0)
    }
    for (ln in lines) {
        parts <- strsplit(ln, ":", fixed = TRUE)[[1L]]
        if (length(parts) < 3L) {
            next
        }
        ctrls <- parts[2L]
        sub <- sub("^/", "", paste(parts[-(1:2)], collapse = ":"))  # path may hold ':'
        if (!nzchar(ctrls)) {
            # v2 unified: files live directly under root/<path>
            dirs <- c(dirs, if (nzchar(sub)) file.path(root, sub) else root)
        } else if (controller %in% strsplit(ctrls, ",", fixed = TRUE)[[1L]]) {
            # v1: files under root/<mount>/<path>; the mount may be the combined
            # controller string ("cpu,cpuacct") or a per-controller symlink.
            for (mnt in unique(c(ctrls, controller))) {
                dirs <- c(dirs,
                          if (nzchar(sub)) file.path(root, mnt, sub) else file.path(root, mnt))
            }
        }
    }
    dirs <- c(dirs, root, file.path(root, controller))  # root fallbacks
    unique(dirs[dir.exists(dirs)])
}

# Parse a cgroup byte-limit file (v2 memory.max / v1 memory.limit_in_bytes)
.readCgroupBytes <- function(path) {
    if (!file.exists(path)) {
        return(NULL)
    }
    val <- tryCatch(readLines(path, n = 1L, warn = FALSE), error = function(e) character())
    if (!length(val) || !nzchar(val[1L]) || val[1L] == "max") {
        return(NULL)
    }
    b <- suppressWarnings(as.numeric(val[1L]))
    if (is.na(b) || b <= 0 || b >= 2^60) {
        return(NULL)
    }
    b
}

# Memory ceiling (bytes) from the job's cgroup (v2 then v1)
.cgroupMemoryBytes <- function(dirs = .cgroupDirs("memory")) {
    for (d in dirs) {
        b <- .readCgroupBytes(file.path(d, "memory.max")) %||%          # v2
            .readCgroupBytes(file.path(d, "memory.limit_in_bytes"))     # v1
        if (!is.null(b)) {
            return(b)
        }
    }
    NULL
}

# Physical RAM (bytes) from /proc/meminfo (Linux only). NULL elsewhere.
.physicalMemoryBytes <- function(path = "/proc/meminfo") {
    if (!file.exists(path)) {
        return(NULL)
    }
    ln <- tryCatch(readLines(path, warn = FALSE), error = function(e) character())
    kb <- grep("^MemTotal:", ln, value = TRUE)
    if (!length(kb)) {
        return(NULL)
    }
    b <- suppressWarnings(as.numeric(sub("^MemTotal:[[:space:]]*([0-9]+).*",
                                         "\\1", kb[1L]))) * 1024
    if (is.na(b) || b <= 0) {
        return(NULL)
    }
    b
}

# Default DuckDB memory_limit when the user has not configured one
.defaultMemoryLimit <- function() {
    ceiling <- .memoryCeilingBytes()
    if (is.null(ceiling)) {
        return(NULL)
    }
    sprintf("%.0fB", floor(ceiling * 0.8))
}

# The memory that this session can use
.memoryCeilingBytes <- function() {
    caps <- c(.slurmMemoryBytes(), .cgroupMemoryBytes(), .physicalMemoryBytes())
    caps <- caps[!is.na(caps) & caps > 0]
    if (!length(caps)) NULL else min(caps)
}

# What R may hold of what a call collects, as a fraction of the ceiling
.R_BUDGET_FRACTION <- 0.25

.rBudgetBytes <- function() {
    ceiling <- .memoryCeilingBytes()
    if (is.null(ceiling)) NULL else floor(ceiling * .R_BUDGET_FRACTION)
}

# The limit on values collected into R when no option sets it
.FALLBACK_MAX_VALUES <- 5e8

.defaultMaxValues <- function() {
    budget <- .rBudgetBytes()
    if (is.null(budget)) .FALLBACK_MAX_VALUES else max(1, floor(budget / 8))
}

# CPU count from an explicit SLURM allocation (per-task, else per-node). NULL
# when unset.
.slurmCpus <- function() {
    n <- suppressWarnings(as.integer(Sys.getenv("SLURM_CPUS_PER_TASK", "")))
    if (!is.na(n) && n > 0) {
        return(n)
    }
    n <- suppressWarnings(as.integer(Sys.getenv("SLURM_CPUS_ON_NODE", "")))
    if (!is.na(n) && n > 0) {
        return(n)
    }
    NULL
}

# floor(quota / period) as a CPU count, or NULL when either is non-positive/NA.
.cgroupQuotaCpus <- function(quota, period) {
    if (is.na(quota) || is.na(period) || quota <= 0 || period <= 0) {
        return(NULL)
    }
    max(1L, as.integer(floor(quota / period)))
}

# CPU count from the job's cgroup CFS quota
.cgroupCpus <- function(dirs = .cgroupDirs("cpu")) {
    for (d in dirs) {
        v2 <- file.path(d, "cpu.max")
        if (file.exists(v2)) {
            val <- tryCatch(strsplit(trimws(readLines(v2, n = 1L, warn = FALSE)),
                                     "[[:space:]]+")[[1L]],
                            error = function(e) character())
            if (length(val) >= 2L && val[1L] != "max") {
                n <- .cgroupQuotaCpus(suppressWarnings(as.numeric(val[1L])),
                                      suppressWarnings(as.numeric(val[2L])))
                if (!is.null(n)) {
                    return(n)
                }
            }
        }
        qf <- file.path(d, "cpu.cfs_quota_us")
        pf <- file.path(d, "cpu.cfs_period_us")
        if (file.exists(qf) && file.exists(pf)) {
            n <- .cgroupQuotaCpus(
                suppressWarnings(as.numeric(readLines(qf, n = 1L, warn = FALSE))),
                suppressWarnings(as.numeric(readLines(pf, n = 1L, warn = FALSE))))
            if (!is.null(n)) {
                return(n)
            }
        }
    }
    NULL
}

# Default DuckDB `threads` when the user has not configured one: the most-
# restrictive detected CPU allocation (SLURM, then cgroup CFS quota).
.defaultThreads <- function() {
    caps <- c(.slurmCpus(), .cgroupCpus())
    caps <- caps[!is.na(caps) & caps > 0]
    if (!length(caps)) {
        return(NULL)
    }
    max(1L, min(caps))
}

#' @importFrom tools R_user_dir
.spillCandidates <- function() {
    cands <- list()
    explicit <- .outOfCoreSetting("DuckDBDataFrame.temp_directory", "BIOCDUCKDB_TEMP_DIRECTORY")
    if (!is.null(explicit)) {
        cands[["the temp_directory setting"]] <- explicit
    }
    slurm <- Sys.getenv("SLURM_TMPDIR", unset = "")
    if (nzchar(slurm)) {
        cands[["SLURM_TMPDIR"]] <- file.path(slurm, "DuckDBDataFrame-spill")
    }
    cands[["the user cache"]] <- file.path(R_user_dir("DuckDBDataFrame", which = "cache"), "temp")
    cands
}

.spillProblem <- function(path) {
    dir.create(path, recursive = TRUE, showWarnings = FALSE, mode = "0700")
    info <- file.info(path, extra_cols = TRUE)
    if (!isTRUE(info[["isdir"]])) {
        return("it is not a directory and could not be made")
    }
    if (file.access(path, 2L) != 0L) {
        return("it cannot be written")
    }
    owner <- info[["uname"]]
    me <- Sys.info()[["effective_user"]]
    if (.Platform$OS.type == "unix" && !is.null(owner) && !is.na(owner) &&
        !is.null(me) && !identical(unname(owner), unname(me))) {
        return(sprintf("it belongs to '%s' and not to '%s'", owner, me))
    }
    NULL
}

.spillDirectory <- function() {
    cands <- .spillCandidates()
    for (nm in names(cands)) {
        problem <- .spillProblem(cands[[nm]])
        if (is.null(problem)) {
            return(cands[[nm]])
        }
        .warnClassed("duckdbdataframe_config_warning", sprintf(
            "DuckDB does not spill to '%s', %s: %s", cands[[nm]], nm, problem))
    }
    NULL
}

.outOfCoreSignature <- function() {
    list(memory_limit = .outOfCoreSetting("DuckDBDataFrame.memory_limit", "BIOCDUCKDB_MEMORY_LIMIT"),
         temp_directory = .outOfCoreSetting("DuckDBDataFrame.temp_directory", "BIOCDUCKDB_TEMP_DIRECTORY"),
         threads = .outOfCoreSetting("DuckDBDataFrame.threads", "BIOCDUCKDB_THREADS"),
         preserve_insertion_order = .outOfCoreSetting("DuckDBDataFrame.preserve_insertion_order",
                                                      "BIOCDUCKDB_PRESERVE_INSERTION_ORDER"),
         slurm_tmpdir = Sys.getenv("SLURM_TMPDIR", unset = ""))
}

#' @export
#' @importFrom DBI dbExecute
#' @rdname DuckDBConnection
configureOutOfCore <- function(conn) {
    ml <- .outOfCoreSetting("DuckDBDataFrame.memory_limit", "BIOCDUCKDB_MEMORY_LIMIT")
    if (is.null(ml)) {
        ml <- .defaultMemoryLimit()
    }
    if (!is.null(ml)) {
        .setDuckDBOption(conn, "memory_limit", ml)
    }
    td <- .spillDirectory()
    if (!is.null(td)) {
        .setDuckDBOption(conn, "temp_directory", td)
    }
    th <- .outOfCoreSetting("DuckDBDataFrame.threads", "BIOCDUCKDB_THREADS")
    if (is.null(th)) {
        dt <- .defaultThreads()
        if (!is.null(dt)) {
            th <- as.character(dt)
        }
    }
    if (!is.null(th)) {
        th_int <- suppressWarnings(as.integer(th))
        if (!is.na(th_int) && th_int > 0L) {
            .setDuckDBOption(conn, "threads", th_int, quote = FALSE)
        } else {
            .warnClassed("duckdbdataframe_config_warning", sprintf(
                "DuckDB did not apply the setting 'threads' = '%s': it is not a positive whole number",
                th))
        }
    }
    pio <- .outOfCoreSetting("DuckDBDataFrame.preserve_insertion_order",
                             "BIOCDUCKDB_PRESERVE_INSERTION_ORDER")
    if (!is.null(pio)) {
        pio_on <- tolower(pio) %in% c("true", "t", "1", "yes")
        .setDuckDBOption(conn, "preserve_insertion_order",
                         if (pio_on) "true" else "false", quote = FALSE)
    }
    invisible(NULL)
}

# Object-storage / HTTP schemes DuckDB httpfs can read.
.isRemotePath <- function(x) {
    is.character(x) && length(x) == 1L && !is.na(x) &&
        grepl("^(s3|s3a|s3n|gs|gcs|az|azure|abfss|r2|hf|http|https)://", x)
}

# Read an s3_* setting from an R option, falling back to an environment variable.
.cloudSetting <- function(option, envvar) {
    val <- getOption(option, default = NULL)
    if (is.null(val)) {
        ev <- Sys.getenv(envvar, unset = "")
        if (nzchar(ev)) val <- ev
    }
    val
}

# (duckdb_setting, R option, env var). Mirrors configureOutOfCore's option->env
# resolution. s3_use_ssl is boolean; the rest are strings.
.CLOUD_SETTINGS <- list(
    c("s3_region",            "DuckDBDataFrame.s3_region",            "BIOCDUCKDB_S3_REGION"),
    c("s3_access_key_id",     "DuckDBDataFrame.s3_access_key_id",     "BIOCDUCKDB_S3_ACCESS_KEY_ID"),
    c("s3_secret_access_key", "DuckDBDataFrame.s3_secret_access_key", "BIOCDUCKDB_S3_SECRET_ACCESS_KEY"),
    c("s3_session_token",     "DuckDBDataFrame.s3_session_token",     "BIOCDUCKDB_S3_SESSION_TOKEN"),
    c("s3_endpoint",          "DuckDBDataFrame.s3_endpoint",          "BIOCDUCKDB_S3_ENDPOINT"),
    c("s3_url_style",         "DuckDBDataFrame.s3_url_style",         "BIOCDUCKDB_S3_URL_STYLE"),
    c("s3_use_ssl",           "DuckDBDataFrame.s3_use_ssl",           "BIOCDUCKDB_S3_USE_SSL")
)

#' @export
#' @rdname DuckDBConnection
#' @importFrom DBI dbExecute
configureCloud <- function(conn) {
    # Ensure httpfs is installed + loaded up front (so a firewalled environment
    # fails early with clear guidance, rather than deferring to a cryptic error
    # mid-read); loadExtension is a no-op once httpfs is already installed and
    # loaded.
    loadExtension(conn, "httpfs", optional = FALSE)
    # s3_* settings only exist once httpfs is loaded, so apply them after.
    for (s in .CLOUD_SETTINGS) {
        val <- .cloudSetting(s[[2L]], s[[3L]])
        if (is.null(val)) next
        if (identical(s[[1L]], "s3_use_ssl")) {
            on <- tolower(as.character(val)) %in% c("true", "t", "1", "yes")
            .setDuckDBOption(conn, "s3_use_ssl", if (on) "true" else "false",
                             quote = FALSE)
        } else {
            .setDuckDBOption(conn, s[[1L]], val,
                             secret = s[[1L]] %in% c("s3_access_key_id",
                                                     "s3_secret_access_key",
                                                     "s3_session_token"))
        }
    }
    invisible(NULL)
}

#' @export
#' @importFrom DBI dbConnect
#' @importFrom duckdb duckdb
#' @rdname DuckDBConnection
acquireDuckDBConn <- function(conn = dbConnect(duckdb(), bigint = "integer64", array = "matrix")) {
    if (is.null(.duckdb$drv)) {
        if (!inherits(conn, "duckdb_connection")) {
            stop("'conn' must be a DuckDB connection")
        }
        setExtensionDirectory(conn)
        configureExtensionAutoloading(conn)
        sig <- .outOfCoreSignature()
        configureOutOfCore(conn)
        .duckdb$drv <- conn
        .duckdb$applied <- sig
    } else {
        sig <- .outOfCoreSignature()
        if (!identical(.duckdb$applied, sig)) {
            .duckdb$applied <- sig
            configureOutOfCore(.duckdb$drv)
        }
    }
    .duckdb$drv
}

#' @export
#' @importFrom DBI dbDisconnect
#' @rdname DuckDBConnection
releaseDuckDBConn <- function() {
    if (!is.null(.duckdb$drv)) {
        dbDisconnect(.duckdb$drv)
        .duckdb$drv <- NULL
    }
    .duckdb$applied <- NULL
    .duckdb$key_table_cache <- new.env()
    .duckdb$schema_cache <- new.env()
    .duckdb$schema_cache$entries <- list()
    invisible(NULL)
}
