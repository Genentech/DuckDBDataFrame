# Operators and column types at their edges. The result of each is checked
# against base R on the same values.

.edge_table <- function() {
    df <- data.frame(id = letters[1:6],
                     x = c(1, NaN, 3, 4, 5, NA),
                     n = c(5L, 3L, 2L, 7L, -7L, NA),
                     y = rep(2, 6),
                     z = c(0, 0, -8, 1, 2, 2))
    path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(df, path)
    list(df = df, path = path,
         dt = DuckDBDataFrame(path, datacols = c("x", "n", "y", "z"), keycol = "id"))
}

.same <- function(lazy, base) {
    expect_equal(unname(as.vector(lazy)), unname(base), ignore_attr = TRUE)
}

test_that("a nested operand keeps its parentheses", {
    e <- .edge_table()
    on.exit(unlink(e$path))
    N <- e$dt[["n"]]; X <- e$dt[["x"]]; Y <- e$dt[["y"]]
    n <- e$df$n; x <- e$df$x; y <- e$df$y
    .same(N - (N - 1L), n - (n - 1L))
    .same(2 - (Y - 1), 2 - (y - 1))
    .same(X - (Y - 1), x - (y - 1))
    .same(X / (Y * 2), x / (y * 2))
    .same((N + 1L) %% 3L, (n + 1L) %% 3L)
    .same(N %/% (N - 3L), n %/% (n - 3L))
    .same(Y ^ (Y - 1), y ^ (y - 1))
    .same(-(X + 1), -(x + 1))
    # a table gets the same treatment as a column
    tb <- e$dt[, c("x", "y")]
    expect_equal(as.data.frame(tb - (tb - 1))[["y"]], rep(1, 6))
})

test_that("a scalar Inf, -Inf or NaN is a typed double", {
    e <- .edge_table()
    on.exit(unlink(e$path))
    X <- e$dt[["x"]]; x <- e$df$x
    .same(X < Inf, x < Inf)
    .same(X > -Inf, x > -Inf)
    .same(X == Inf, x == Inf)
    .same(Inf > X, Inf > x)
    .same(X + Inf, x + Inf)
    .same(X - Inf, x - Inf)
    .same(X * -Inf, x * -Inf)
    .same(X * NaN, x * NaN)
    .same(X + NaN, x + NaN)
    # a comparison with a NaN is NA
    .same(X == NaN, x == NaN)
    .same(NaN < X, NaN < x)
    expect_true(all(is.na(as.vector(X > NaN))))
    expect_true(is.nan(as.vector(X * NaN)[1L]))
})

test_that("a comparison with a column that has no NA still treats a stored NaN as NaN", {
    path <- tempfile(fileext = ".parquet")
    on.exit(unlink(path))
    arrow::write_parquet(data.frame(id = letters[1:4], x = c(1, NaN, 3, 4)), path)
    X <- DuckDBDataFrame(path, datacols = "x", keycol = "id")[["x"]]
    expect_identical(unname(as.vector(is.nan(X))), c(FALSE, TRUE, FALSE, FALSE))
    expect_identical(unname(as.vector(X > 2)), c(FALSE, NA, TRUE, TRUE))
    expect_identical(unname(as.vector(X == X)), c(TRUE, NA, TRUE, TRUE))
})

test_that("integer division by zero is NA as in R, and is not for a double", {
    e <- .edge_table()
    on.exit(unlink(e$path))
    N <- e$dt[["n"]]; Z <- e$dt[["z"]]
    n <- e$df$n; z <- e$df$z
    .same(N %/% 0L, n %/% 0L)
    .same(N %% 0L, n %% 0L)
    .same(N %/% 3L, n %/% 3L)
    .same(N %/% -3L, n %/% -3L)
    .same(N %% -3L, n %% -3L)
    .same(N %/% 0, n %/% 0)
    .same(Z %/% 0, z %/% 0)
    .same(Z %% 0, z %% 0)
    .same(Z %% -3, z %% -3)
})

test_that("x^0 and 1^y are 1 for any x and y, an NA included", {
    e <- .edge_table()
    on.exit(unlink(e$path))
    X <- e$dt[["x"]]; Y <- e$dt[["y"]]; Z <- e$dt[["z"]]; N <- e$dt[["n"]]
    x <- e$df$x; y <- e$df$y; z <- e$df$z; n <- e$df$n
    .same(X ^ 0, x ^ 0)
    .same(N ^ 0L, n ^ 0L)
    .same((Y - 1) ^ NaN, (y - 1) ^ NaN)
    .same(Y ^ NaN, y ^ NaN)
    .same(1 ^ X, 1 ^ x)
    .same(Z ^ -1, z ^ -1)
    .same(Z ^ (1 / 3), z ^ (1 / 3))
    .same(2 ^ Z, 2 ^ z)
    .same(Z ^ Z, z ^ z)
    .same(N ^ 2L, n ^ 2L)
    .same(-N ^ 2, -n ^ 2)
})

test_that("coltypes<- refuses a value that would change nothing or the wrong thing", {
    e <- .edge_table()
    on.exit(unlink(e$path))
    tb <- e$dt[["n"]]@table
    dt <- e$dt[, c("x", "n")]
    expect_error(coltypes(dt) <- c(zzz = "character"), class = "duckdbdataframe_bad_coltypes")
    expect_error(coltypes(dt) <- c(n = "double", zzz = "character"),
                 class = "duckdbdataframe_bad_coltypes")
    expect_error(coltypes(dt) <- c("character"), class = "duckdbdataframe_bad_coltypes")
    expect_error(coltypes(dt) <- c("character", "integer", "double"),
                 class = "duckdbdataframe_bad_coltypes")
    expect_error(coltypes(dt) <- c(n = "double", n = "integer"),
                 class = "duckdbdataframe_bad_coltypes")
    expect_error(coltypes(dt) <- c(n = NA_character_), class = "duckdbdataframe_bad_coltypes")
    expect_error(coltypes(dt) <- 1:2, class = "duckdbdataframe_bad_coltypes")
    expect_error(coltypes(dt) <- c(n = "nonsense"), "'type' must be one of")
    # the accepted forms
    coltypes(dt) <- c(n = "double")
    expect_identical(unname(coltypes(dt)), c("double", "double"))
    coltypes(dt) <- c("character", "integer")
    expect_identical(unname(coltypes(dt)), c("character", "integer"))
    coltypes(tb) <- "character"
    expect_identical(unname(coltypes(tb)), "character")
})

test_that("coltypes() on a table that DuckDB cannot evaluate does not fail on a missing name", {
    path <- tempfile(fileext = ".parquet")
    on.exit(unlink(path))
    arrow::write_parquet(data.frame(id = c("p", "q"), a = c(1, 2), b = c("u", "v")), path)
    d <- DuckDBDataFrame(path, datacols = c("a", "b"), keycol = "id")
    expect_no_error(ct <- coltypes(d + 1))
    expect_identical(names(ct), c("a", "b"))
})

test_that("columns whose names differ only by case keep their own types", {
    path <- tempfile(fileext = ".parquet")
    on.exit(unlink(path))
    arrow::write_parquet(data.frame(id = c("p", "q"), a = c(1, 2), A = c(3L, 4L),
                                    b = c("u", "v"), B = c(TRUE, FALSE)), path)
    d <- DuckDBDataFrame(path, datacols = c("a", "A", "b", "B"), keycol = "id")
    expect_identical(unname(coltypes(d)), c("double", "integer", "character", "logical"))
    expect_identical(unname(coltypes(d[, c("a", "A")] + 1)), c("double", "double"))
    r <- as.data.frame(d[, c("a", "A")] + 1)
    expect_identical(r[["a"]], c(2, 3))
    expect_identical(r[["A"]], c(4, 5))
})

test_that("a NaN is found whatever the statistics of its Parquet column say", {
    # DuckDB folds isnan() and the printf() test of is.nan() from the smallest
    # and largest value of a file, which leave the NaN out
    for (v in list(c(1, NaN, 1, 1), c(0, NaN, 0, 0), c(2, NaN, 3, 5), c(NaN, 2, 2, 2), c(2, NaN, 2))) {
        path <- tempfile(fileext = ".parquet")
        arrow::write_parquet(data.frame(id = letters[seq_along(v)], x = v), path)
        X <- DuckDBDataFrame(path, datacols = "x", keycol = "id")[["x"]]
        .same(is.nan(X), is.nan(v))
        .same(is.na(X), is.na(v))
        .same(X == 1, v == 1)
        .same(X >= 0, v >= 0)
        .same(X <= 1, v <= 1)
        .same(X != 5, v != 5)
        .same(X ^ 2, v ^ 2)
        .same(1 ^ X, 1 ^ v)
        .same(0 ^ X, 0 ^ v)
        .same(pmax(X, 1), pmax(v, 1))
        expect_identical(sum(X), sum(v))
        expect_equal(sum(X, na.rm = TRUE), sum(v, na.rm = TRUE))
        expect_equal(mean(X, na.rm = TRUE), mean(v, na.rm = TRUE))
        expect_identical(max(X), max(v))
        unlink(path)
    }
})

test_that("Arith agrees with R at zero, negative numbers, NA, NaN and the infinities", {
    vals <- c(-Inf, -3, -1.5, -1, -0.5, 0, 0.5, 1, 1.5, 2, 3, Inf, NaN, NA)
    g <- expand.grid(a = vals, b = vals)
    df <- data.frame(id = sprintf("r%03d", seq_len(nrow(g))), a = g$a, b = g$b)
    path <- tempfile(fileext = ".parquet")
    on.exit(unlink(path))
    arrow::write_parquet(df, path)
    d <- DuckDBDataFrame(path, datacols = c("a", "b"), keycol = "id")
    A <- d[["a"]]; B <- d[["b"]]
    .same(A ^ B, g$a ^ g$b)
    .same(A %% B, g$a %% g$b)
    .same(A %/% B, g$a %/% g$b)
    .same(A + B, g$a + g$b)
    .same(A - B, g$a - g$b)
    .same(A * B, g$a * g$b)
    .same(A / B, g$a / g$b)
    .same(A == B, g$a == g$b)
    .same(A < B, g$a < g$b)
    .same(A >= B, g$a >= g$b)
})

test_that("Arith of integers agrees with R at zero and negative numbers, and stays integer", {
    vals <- c(-7L, -3L, -1L, 0L, 1L, 2L, 5L, NA)
    g <- expand.grid(a = vals, b = vals)
    df <- data.frame(id = sprintf("r%03d", seq_len(nrow(g))), a = g$a, b = g$b)
    path <- tempfile(fileext = ".parquet")
    on.exit(unlink(path))
    arrow::write_parquet(df, path)
    d <- DuckDBDataFrame(path, datacols = c("a", "b"), keycol = "id")
    A <- d[["a"]]; B <- d[["b"]]
    .same(A %% B, g$a %% g$b)
    .same(A %/% B, g$a %/% g$b)
    .same(A %% 3L, g$a %% 3L)
    .same(A %/% 0L, g$a %/% 0L)
    .same(A ^ B, g$a ^ g$b)
    expect_identical(unname(type(A %% B)), "integer")
    expect_identical(unname(type(A %/% B)), "integer")
    expect_identical(unname(type(A %% 2)), "double")
})

test_that("sign() keeps a NaN on every double column of a multi-column table", {
    path <- tempfile(fileext = ".parquet")
    on.exit(unlink(path))
    df <- data.frame(id = letters[1:4],
                     x = c(1, NaN, -3, NA),
                     y = c(NaN, 0, 2, -2),
                     n = c(5L, 3L, -7L, NA))
    arrow::write_parquet(df, path)
    dt <- DuckDBDataFrame(path, datacols = c("x", "y", "n"), keycol = "id")
    all_dbl <- sign(dt[, c("x", "y")])
    .same(all_dbl[["x"]], sign(df$x))
    .same(all_dbl[["y"]], sign(df$y))
    mixed <- sign(dt[, c("x", "n")])
    .same(mixed[["x"]], sign(df$x))
    .same(mixed[["n"]], sign(df$n))
    tbl <- DuckDBTable(path, datacols = c("x", "y", "n"), keycols = "id")
    .same(as.data.frame(sign(tbl[, c("x", "y")]))[["x"]], sign(df$x))
    .same(as.data.frame(sign(tbl[, c("x", "n")]))[["x"]], sign(df$x))
})

test_that("%/% and %% on a mixed-type table keep the integer column integer", {
    e <- .edge_table()
    on.exit(unlink(e$path))
    mixed <- e$dt[, c("x", "n")]
    n <- e$df$n
    got <- mixed %/% 0L
    expect_identical(unname(coltypes(got)), c("double", "integer"))
    .same(got[["n"]], n %/% 0L)
    got <- mixed %/% 3L
    expect_identical(unname(coltypes(got)), c("double", "integer"))
    .same(got[["n"]], n %/% 3L)
    got <- mixed %% 3L
    expect_identical(unname(coltypes(got)), c("double", "integer"))
    .same(got[["n"]], n %% 3L)
    tbl <- DuckDBTable(e$path, datacols = c("x", "n"), keycols = "id")
    expect_identical(unname(coltypes(tbl %/% 0L)), c("double", "integer"))
    expect_identical(unname(coltypes(tbl %/% 3L)), c("double", "integer"))
    expect_identical(unname(coltypes(tbl %% 3L)), c("double", "integer"))
})
