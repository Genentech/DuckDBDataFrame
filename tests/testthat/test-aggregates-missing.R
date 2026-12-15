# Aggregates of a lazy column or table follow base R for NA and NaN, with
# na.rm = FALSE and na.rm = TRUE.

.aggr_table <- function(v, name = "x") {
    d <- data.frame(id = sprintf("k%02d", seq_along(v)))
    d[[name]] <- v
    path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(d, path)
    list(df = DuckDBDataFrame(path, datacols = name, keycol = "id"), path = path)
}

# R leaves it unspecified whether a mix of NA and NaN gives NA or NaN, so
# 'arbitrary' lets the two stand for each other
.same_aggregate <- function(got, want, arbitrary = FALSE) {
    got <- as.numeric(got)
    want <- as.numeric(want)
    if (length(got) != length(want)) {
        return(FALSE)
    }
    if (arbitrary) {
        got[is.nan(got)] <- NA
        want[is.nan(want)] <- NA
    }
    identical(is.nan(got), is.nan(want)) &&
        identical(is.na(got) & !is.nan(got), is.na(want) & !is.nan(want)) &&
        isTRUE(all.equal(got[!is.na(got)], want[!is.na(want)], tolerance = 1e-9))
}

test_that("min, max, sum, range, prod, mean, var, sd and median follow base R for NA and NaN", {
    datasets <- list(
        finite = c(4, 1, 7, 2, 9, 3),
        na = c(4, NA, 7, 2, 9, 3),
        nan = c(4, NaN, 7, 2, 9, 3),
        mixed = c(4, NA, NaN, 2, 9, 3),
        allna = rep(NA_real_, 4),
        inf = c(4, Inf, 7, -Inf, 9, 3),
        single = 5,
        nan_nona = c(NaN, 1, 2, 3))
    exprs <- c("min(x%s)", "max(x%s)", "sum(x%s)", "range(x%s)", "prod(x%s)",
               "mean(x%s)", "var(x%s)", "sd(x%s)", "median(x%s)")
    for (nm in names(datasets)) {
        v <- datasets[[nm]]
        fx <- .aggr_table(v)
        on.exit(unlink(fx$path), add = TRUE)
        objs <- list(column = fx$df[["x"]], table = fx$df)
        for (na.rm in c(FALSE, TRUE)) {
            arg <- paste0(", na.rm = ", na.rm)
            for (e in exprs) {
                txt <- sprintf(e, arg)
                want <- suppressWarnings(eval(parse(text = txt), list(x = v)))
                for (on in names(objs)) {
                    got <- suppressWarnings(eval(parse(text = txt), list(x = objs[[on]])))
                    expect_true(.same_aggregate(got, want, arbitrary = nm == "mixed"),
                                info = sprintf("%s: %s on a %s", nm, txt, on))
                }
            }
        }
    }
})

test_that("any() and all() follow base R for a logical column with NA", {
    for (v in list(c(TRUE, FALSE, TRUE), c(FALSE, FALSE), c(TRUE, NA), c(FALSE, NA),
                   c(NA, NA), c(TRUE, TRUE))) {
        fx <- .aggr_table(v)
        x <- fx$df[["x"]]
        for (na.rm in c(FALSE, TRUE)) {
            info <- sprintf("%s, na.rm = %s", paste(v, collapse = " "), na.rm)
            expect_identical(any(x, na.rm = na.rm), any(v, na.rm = na.rm), info = info)
            expect_identical(all(x, na.rm = na.rm), all(v, na.rm = na.rm), info = info)
        }
        unlink(fx$path)
    }
})

test_that("min and max of an integer column stay integers", {
    v <- c(3L, 1L, NA, 7L)
    fx <- .aggr_table(v)
    on.exit(unlink(fx$path))
    x <- fx$df[["x"]]
    for (na.rm in c(FALSE, TRUE)) {
        expect_identical(min(x, na.rm = na.rm), min(v, na.rm = na.rm))
        expect_identical(max(x, na.rm = na.rm), max(v, na.rm = na.rm))
    }
    expect_equal(sum(x, na.rm = TRUE), 11)
    expect_true(is.na(sum(x)))
})

test_that("aggregates of a table with no rows are the values base R gives for an empty set", {
    d <- data.frame(id = character(0), x = numeric(0))
    path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(d, path)
    on.exit(unlink(path))
    x <- DuckDBDataFrame(path, datacols = "x", keycol = "id")[["x"]]
    expect_identical(length(x), 0L)
    for (na.rm in c(FALSE, TRUE)) {
        expect_identical(sum(x, na.rm = na.rm), 0)
        expect_identical(prod(x, na.rm = na.rm), 1)
        expect_identical(suppressWarnings(min(x, na.rm = na.rm)), Inf)
        expect_identical(suppressWarnings(max(x, na.rm = na.rm)), -Inf)
        expect_identical(mean(x, na.rm = na.rm), NaN)
        expect_identical(var(x, na.rm = na.rm), NA_real_)
    }
})

test_that("na.rm has to be TRUE or FALSE", {
    fx <- .aggr_table(c(1, 2, 3))
    on.exit(unlink(fx$path))
    x <- fx$df[["x"]]
    expect_error(sum(x, na.rm = NA), "na.rm")
    expect_error(mean(x, na.rm = "yes"), "na.rm")
})

test_that("quantile, IQR and mad follow base R for NA and NaN", {
    datasets <- list(finite = c(4, 1, 7, 2, 9, 3), odd = c(5, 1, 9, 2, 8),
                     na = c(4, NA, 7, 2, 9, 3), nan = c(4, NaN, 7, 2, 9, 3),
                     allna = rep(NA_real_, 3), single = 5)
    # base R raises an error for a missing value unless na.rm = TRUE
    both <- function(got, want, info) {
        if (inherits(want, "try-error")) {
            expect_true(inherits(got, "try-error"), info = info)
        } else {
            expect_false(inherits(got, "try-error"), info = info)
            expect_true(.same_aggregate(got, want), info = info)
        }
    }
    for (nm in names(datasets)) {
        v <- datasets[[nm]]
        fx <- .aggr_table(v)
        on.exit(unlink(fx$path), add = TRUE)
        objs <- list(column = fx$df[["x"]], table = fx$df)
        for (na.rm in c(FALSE, TRUE)) {
            for (on in names(objs)) {
                o <- objs[[on]]
                info <- sprintf("%s, na.rm = %s, %s", nm, na.rm, on)
                probs <- c(0.1, 0.5, 0.9)
                both(try(quantile(o, probs, na.rm = na.rm, names = FALSE), silent = TRUE),
                     try(quantile(v, probs, na.rm = na.rm, names = FALSE), silent = TRUE),
                     paste("quantile:", info))
                both(try(IQR(o, na.rm = na.rm), silent = TRUE),
                     try(IQR(v, na.rm = na.rm), silent = TRUE), paste("IQR:", info))
                both(try(mad(o, na.rm = na.rm), silent = TRUE),
                     try(mad(v, na.rm = na.rm), silent = TRUE), paste("mad:", info))
            }
        }
    }
})

# DuckDB 2.0.1 leaves a NaN out of the statistics of a Parquet row group when it
# is the first value of the group, and then folds isnan() and the comparisons on
# the column to the statistics. The aggregates must not depend on how the file
# was written: with or without statistics, one row group or many, a NaN first or
# last in a group.
test_that("min, var, sd, median and mad follow base R whatever the Parquet statistics say", {
    datasets <- list(nan_first = c(NaN, 2, 3, 5), nan_first_equal = c(NaN, 2, 2),
                     nan_mid = c(2, NaN, 3, 5), nan_last = c(2, 3, 5, NaN),
                     nan_and_na = c(NaN, NA, 2, 3), nan_inf = c(NaN, Inf, -Inf, 1),
                     clean = c(0.1 + 0.2, 0.3, 0.1))
    exprs <- c("min(x%s)", "var(x%s)", "sd(x%s)", "median(x%s)", "mad(x%s)")
    for (nm in names(datasets)) {
        v <- datasets[[nm]]
        for (statistics in c(TRUE, FALSE)) for (chunk in c(length(v), 2L)) {
            path <- tempfile(fileext = ".parquet")
            on.exit(unlink(path), add = TRUE)
            arrow::write_parquet(data.frame(id = seq_along(v), x = v), path,
                                 chunk_size = chunk, write_statistics = statistics)
            tbl <- DuckDBDataFrame(path, datacols = "x", keycol = "id")
            for (na.rm in c(FALSE, TRUE)) for (e in exprs) {
                txt <- sprintf(e, paste0(", na.rm = ", na.rm))
                want <- suppressWarnings(eval(parse(text = txt), list(x = v)))
                for (obj in list(tbl[["x"]])) {
                    got <- suppressWarnings(eval(parse(text = txt), list(x = obj)))
                    expect_true(.same_aggregate(got, want, arbitrary = nm == "nan_and_na"),
                                info = sprintf("%s: %s, statistics %s, chunk %d", nm, txt, statistics, chunk))
                }
            }
        }
    }
})

test_that("quantile sends every probability in one query and returns base R's answer", {
    set.seed(9)
    v <- c(runif(1000), 3, 7)
    fx <- .aggr_table(v)
    on.exit(unlink(fx$path))
    x <- fx$df[["x"]]
    # 0.1 * 1000 is exactly 100 in a double and 100.00000000000001 as a decimal:
    # the probabilities must reach quantile_disc as doubles, not as decimals
    probs <- c(0.1, 0.7, 0.9, 1 / 3, 0.25)
    expect_equal(quantile(x, probs, type = 1), quantile(v, probs, type = 1))
    expect_equal(quantile(x, probs, type = 7), quantile(v, probs, type = 7))
    expect_equal(quantile(x, seq(0, 1, 0.01), type = 7), quantile(v, seq(0, 1, 0.01), type = 7))
    expect_equal(quantile(x, c(0.5, 0.5, 0.1), names = FALSE), quantile(v, c(0.5, 0.5, 0.1), names = FALSE))
    expect_equal(quantile(x, c(NA, 0.5)), quantile(v, c(NA, 0.5)))
    expect_length(quantile(x, numeric(0)), 0L)
    expect_error(quantile(x, 1.5), "outside")
    # nothing left to rank gives NA for every probability, as in base R
    for (u in list(c(NaN, NaN), rep(NA_real_, 3), numeric(0))) {
        y <- .aggr_table(u)
        on.exit(unlink(y$path), add = TRUE)
        expect_equal(quantile(y$df[["x"]], c(0.25, 0.75), na.rm = TRUE),
                     quantile(u, c(0.25, 0.75), na.rm = TRUE))
    }
    # a NaN or NA is an error unless na.rm = TRUE, whatever the statistics say
    path <- tempfile(fileext = ".parquet")
    on.exit(unlink(path), add = TRUE)
    arrow::write_parquet(data.frame(id = 1:4, x = c(NaN, 2, 3, 5)), path, chunk_size = 4L)
    z <- DuckDBDataFrame(path, datacols = "x", keycol = "id")[["x"]]
    expect_error(quantile(z), "missing values and NaN's not allowed")
    expect_equal(quantile(z, na.rm = TRUE), quantile(c(NaN, 2, 3, 5), na.rm = TRUE))
})

test_that("sum of an integer column is an integer, as in base R", {
    v <- c(3L, 1L, NA, 7L)
    fx <- .aggr_table(v)
    on.exit(unlink(fx$path))
    x <- fx$df[["x"]]
    expect_identical(sum(x, na.rm = TRUE), sum(v, na.rm = TRUE))
    expect_identical(sum(x), sum(v))
    expect_type(sum(.aggr_table(c(1.5, 2))$df[["x"]]), "double")
})

test_that("aggregates reject arguments they would ignore", {
    fx <- .aggr_table(c(1, 2, 3))
    on.exit(unlink(fx$path))
    x <- fx$df[["x"]]
    expect_error(max(x, 100), "single object")
    expect_error(sum(x, x), "single object")
    expect_error(range(x, finite = TRUE), "single object")
    expect_error(mad(x, center = 5), "not supported")
    expect_error(mad(x, low = TRUE), "not supported")
})
