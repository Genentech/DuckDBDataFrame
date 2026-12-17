# The cap on the range list of a key filter, and integer keys compared as
# integers (not as text) when a collect orders its rows and when a character
# subscript is looked up. None of this changes a result: these tests pin the
# results and the SQL against base-R oracles. They are pins, not regression
# tests of speed (a speed gain cannot fail a test without being flaky).

skip_if_not_installed("arrow")

# ---- .find_contiguous_ranges ------------------------------------------------

.naive_ranges <- function(x) {
    x <- sort(unique(x[!is.na(x)]))
    if (length(x) == 0L) return(list())
    run <- cumsum(c(TRUE, as.numeric(diff(x)) != 1))
    unname(lapply(split(seq_along(x), run), function(i) c(x[min(i)], x[max(i)])))
}

test_that(".find_contiguous_ranges without a cap is the list of runs", {
    f <- DuckDBDataFrame:::.find_contiguous_ranges
    set.seed(7)
    cases <- list(integer(0), 4L, c(4L, 5L), c(4L, 6L), 5:1, c(3L, 3L, 4L, 9L, 9L),
                  sort(sample.int(500L, 120L)), sample.int(500L, 120L), c(NA, 2L, 3L, NA, 8L),
                  c(-3L, -2L, 0L, 1L))
    for (x in cases) {
        expect_identical(f(x), .naive_ranges(x))
        if (anyNA(x)) next   # keys are never NA
        x64 <- bit64::as.integer64(x)
        expect_identical(lapply(f(x64), as.character),
                         lapply(.naive_ranges(x), function(r) as.character(bit64::as.integer64(r))))
    }
    big <- bit64::as.integer64(3e9) + c(0:2, 10L)
    expect_identical(vapply(f(big), function(r) as.character(r[2L]), ""),
                     as.character(bit64::as.integer64(3e9) + c(2L, 10L)))
})

test_that(".find_contiguous_ranges stops at the cap: the runs, or NULL when there are more", {
    f <- DuckDBDataFrame:::.find_contiguous_ranges
    runs <- function(m) unlist(lapply(seq_len(m) - 1L, function(i) i * 10L + 1:3))
    for (m in c(1L, 9L, 10L, 11L, 255L, 256L, 257L, 2000L)) {
        x <- runs(m)
        expect_identical(f(x, 256L), if (m <= 256L) .naive_ranges(x) else NULL)
        expect_identical(f(x, 10L), if (m <= 10L) .naive_ranges(x) else NULL)
        expect_identical(f(rev(x), 10L), f(x, 10L))          # order of the request is immaterial
        expect_identical(f(c(x, x), 10L), f(x, 10L))         # so are duplicates
    }
    expect_identical(f(integer(0), 0L), list())
    expect_identical(f(5L, 1L), list(c(5L, 5L)))
    expect_null(f(c(1L, 3L), 1L))
    expect_identical(f(c(1L, 3L), 2L), list(c(1L, 1L), c(3L, 3L)))
})

.render <- function(x) as.character(dbplyr::sql_render(tblconn(x)))
.count <- function(pat, s) lengths(regmatches(s, gregexpr(pat, s)))

test_that("a key filter uses BETWEEN for up to the cap of runs and a join beyond it", {
    f <- tempfile(fileext = ".parquet")
    on.exit(unlink(f))
    n <- 3000L
    arrow::write_parquet(data.frame(id = seq_len(n), v = seq_len(n) * 2), f)
    x <- DuckDBDataFrame(f, keycol = "id")
    keys <- function(m, len) unlist(lapply(seq_len(m) - 1L, function(i) i * 11L + seq_len(len)))

    for (spec in list(list(256L, 10L, TRUE), list(257L, 10L, FALSE),   # k = 2560: cap is 256
                      list(10L, 3L, TRUE), list(11L, 3L, FALSE))) {    # k = 30: cap is 10
        sel <- keys(spec[[1L]], spec[[2L]])
        y <- x[sel, ]
        s <- .render(y)
        if (spec[[3L]]) {
            expect_identical(.count("BETWEEN", s), spec[[1L]])
            expect_false(grepl("EXISTS", s))
        } else {
            expect_true(grepl("EXISTS|IN \\(", s))
            expect_lt(.count("BETWEEN", s), 2L)
        }
        df <- as.data.frame(y)
        expect_identical(rownames(df), as.character(sel))
        expect_identical(df$v, sel * 2)
    }
})

test_that("a numbered table keeps scattered and clustered positions in order", {
    f <- tempfile(fileext = ".parquet")
    on.exit(unlink(f))
    n <- 3000L
    arrow::write_parquet(data.frame(v = seq_len(n)), f)
    x <- DuckDBDataFrame(f)
    scattered <- seq(1L, n, 7L)
    clustered <- unlist(lapply(0:9, function(i) i * 100L + 1:5))
    for (pos in list(scattered, clustered, 5:100, 3L, seq_len(n), seq(2L, n, 2L))) {
        expect_identical(as.data.frame(x[pos, , drop = FALSE])$v, pos)
    }
    expect_identical(.count("BETWEEN", .render(x[clustered, ])), 10L)
    expect_identical(.count("BETWEEN", .render(x[scattered, ])), 0L)  # too many runs: joined
})

# ---- stored key order, integer keys -----------------------------------------

test_that(".storedKeyOrderOf equals .storedKeyOrder of the key as text", {
    of <- DuckDBDataFrame:::.storedKeyOrderOf
    old <- DuckDBDataFrame:::.storedKeyOrder
    unl <- function(k) { names(k) <- rep(NA_character_, length(k)); k }
    for (k in list(c(3L, 1L, 2L), bit64::as.integer64(c(3e9, 1, 2)), c("b", "", "a"), c(-1L, 0L, 5L))) {
        for (v in list(k, rev(k), k[c(1L, 1L, 2L)], k[1:2], c(k, k[1L]))) {
            for (kc in list(k, unl(k))) {
                expect_identical(of(kc, v), old(as.character(kc), v))
            }
        }
    }
    expect_identical(of(unl(c(1L, 2L)), bit64::as.integer64(c(2, 1))), c(2L, 1L))   # integer vs integer64
    expect_identical(of(unl(c(1L, 2L)), c("2", "1")), c(2L, 1L))                      # other types: as text
    expect_null(of(unl(c(1L, 2L, 3L)), c(1L, NA, 3L)))
    expect_identical(of(c(a = 10L, b = 20L), c("b", "a")), c(2L, 1L))                # labeled
})

test_that("a collect of an integer-keyed table is in stored key order, however the file is ordered", {
    f <- tempfile(fileext = ".parquet")
    on.exit(unlink(f))
    set.seed(2)
    d <- data.frame(id = sample(c(-5L, 0L, 7L, 100000L, 2147483647L, 12L)), v = 1:6)
    arrow::write_parquet(d, f)
    x <- DuckDBDataFrame(f, keycol = "id")
    df <- as.data.frame(x)
    expect_identical(df$v, d$v[match(sort(d$id), d$id)])
    expect_identical(df$v, as.vector(x$v) |> unname())
    y <- x[rev(rownames(x)), ]
    expect_identical(as.data.frame(y)$v, rev(df$v))
})

# ---- character subscripts on integer keys -----------------------------------

test_that("a character subscript of an integer key matches the canonical text only", {
    f <- tempfile(fileext = ".parquet")
    on.exit(unlink(f))
    arrow::write_parquet(data.frame(id = c(1L, 2L, 10L, 11L, 100L, -4L, 0L), v = 1:7), f)
    x <- DuckDBDataFrame(f, keycol = "id")
    expect_identical(as.data.frame(x[c("10", "1"), ])$v, c(3L, 1L))   # in the order asked
    expect_identical(as.data.frame(x[c("-4", "0"), ])$v, c(6L, 7L))
    for (bad in c("01", "1e1", " 1", "+1", "1.0", "-0", "x", "", NA_character_, "3000000000")) {
        expect_error(x[bad, ], "invalid names", info = bad)
    }
    expect_error(x[c("1", "01", "2"), ], "'01'")
    # the stored key is above 2^31
    g <- tempfile(fileext = ".parquet")
    on.exit(unlink(g), add = TRUE)
    arrow::write_parquet(data.frame(id = bit64::as.integer64(3e9) + 0:2, v = 1:3), g)
    z <- DuckDBDataFrame(g, keycol = "id")
    expect_identical(as.data.frame(z[c("3000000002", "3000000000"), ])$v, c(3L, 1L))
    expect_error(z["03000000001", ], "invalid names")
    expect_error(z["3000000003", ], "invalid names")
})

test_that("a character subscript of labeled and string keys is unchanged", {
    f <- tempfile(fileext = ".parquet")
    on.exit(unlink(f))
    arrow::write_parquet(data.frame(id = c("", "a", "01", "1"), v = 1:4), f)
    x <- DuckDBDataFrame(f, keycol = "id")
    expect_identical(as.data.frame(x[c("01", ""), ])$v, c(3L, 1L))
    expect_identical(as.data.frame(x["1", ])$v, 4L)
    expect_error(x["b", ], "invalid names")
})

test_that(".find_contiguous_ranges keeps keys apart when their gap overflows an integer", {
    f <- DuckDBDataFrame:::.find_contiguous_ranges
    ends <- function(r) vapply(r, function(z) paste(as.character(z), collapse = ":"), "")
    expect_identical(ends(f(c(-2147483647L, 2147483647L))), c("-2147483647:-2147483647", "2147483647:2147483647"))
    expect_identical(ends(f(c(-2147483647L, 0L, 1L, 2147483647L))),
                     c("-2147483647:-2147483647", "0:1", "2147483647:2147483647"))
    i64 <- bit64::as.integer64(c("-9000000000000000000", "9000000000000000000"))
    expect_identical(ends(f(i64)), c("-9000000000000000000:-9000000000000000000",
                                     "9000000000000000000:9000000000000000000"))
    # missing keys name no row and start no run
    na64 <- bit64::as.integer64(c(3, NA, 1, 2, 7))
    expect_identical(ends(f(na64)), c("1:3", "7:7"))
    expect_identical(ends(f(c(3L, NA, 1L, 2L, 7L))), c("1:3", "7:7"))
    expect_identical(f(bit64::as.integer64(NA)), list())
    expect_identical(f(NA_integer_), list())
})

test_that("integer64 keys that include the maximum stay apart when they are not in order", {
    f <- DuckDBDataFrame:::.find_contiguous_ranges
    mx <- bit64::as.integer64("9223372036854775807")
    one <- bit64::as.integer64(1)
    ends <- function(r) vapply(r, function(z) paste(as.character(z), collapse = ":"), "")
    expect_identical(ends(f(c(mx, one))), c("1:1", paste0(as.character(mx), ":", as.character(mx))))
    expect_identical(ends(f(c(mx, mx - 1, one))),
                     c("1:1", paste0(as.character(mx - 1), ":", as.character(mx))))

    # the file also holds a row between the two keys. reversing the keys must
    # keep those two rows, in the order asked, and not the row between them.
    d <- data.frame(id = c(one, bit64::as.integer64(2), mx), v = c(10L, 20L, 40L))
    p <- tempfile(fileext = ".parquet"); on.exit(unlink(p), add = TRUE)
    arrow::write_parquet(d, p)
    x <- DuckDBDataFrame(p, datacols = "v", keycol = list(id = c(one, mx)))
    expect_identical(as.data.frame(x)$v, c(10L, 40L))
    expect_identical(as.data.frame(x[2:1, , drop = FALSE])$v, c(40L, 10L))
})

test_that("a key set whose keys lie more than .Machine$integer.max apart selects exactly those rows", {
    d <- data.frame(id = c(-2147483647L, 0L, 1L, 2147483647L), v = c(10L, 20L, 30L, 40L))
    p <- tempfile(fileext = ".parquet"); on.exit(unlink(p), add = TRUE)
    arrow::write_parquet(d, p)
    x <- DuckDBDataFrame(p, keycol = list(id = c(-2147483647L, 2147483647L)))
    got <- as.data.frame(x)
    expect_identical(got$v, c(10L, 40L))
    expect_identical(nrow(got), 2L)
})
