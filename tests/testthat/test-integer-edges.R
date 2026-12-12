# Integers at the ends of their range. The values are exact or the call fails:
# a number is never rounded to a double behind the back of the caller.

.int_edges <- function() {
    tb <- arrow::arrow_table(
        id = c("a", "b", "c"),
        u8 = arrow::Array$create(c(255L, 1L, NA), arrow::uint8()),
        i8 = arrow::Array$create(c(127L, -128L, 5L), arrow::int8()),
        i64 = arrow::Array$create(bit64::as.integer64(c("9007199254740993", "-9007199254740993", "3")),
                                  arrow::int64()))
    path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(tb, path)
    list(path = path,
         table = DuckDBDataFrame(path, datacols = c("u8", "i8", "i64"), keycol = "id"))
}

test_that("a sum of narrow integers does not overflow", {
    e <- .int_edges()
    on.exit(unlink(e$path))
    expect_equal(sum(e$table[["u8"]], na.rm = TRUE), 256)
    expect_equal(sum(e$table[["i8"]]), 4)
    expect_equal(mean(e$table[["u8"]], na.rm = TRUE), 128)
})

test_that("arithmetic on a narrow integer is done as base R does it, in 32 bits", {
    # DuckDB does the arithmetic in the type of the column, so u8 + 1L at 255 was an
    # overflow. An integer of 8 or 16 bits is an R integer, and is read as one.
    e <- .int_edges()
    on.exit(unlink(e$path))
    u8 <- c(255L, 1L, NA)
    i8 <- c(127L, -128L, 5L)
    expect_identical(unname(as.vector(e$table[["u8"]] + 1L)), u8 + 1L)
    expect_identical(unname(as.vector(e$table[["u8"]] * 2L)), u8 * 2L)
    expect_identical(unname(as.vector(e$table[["u8"]] * e$table[["u8"]])), u8 * u8)
    expect_identical(unname(as.vector(e$table[["i8"]] * 2L)), i8 * 2L)
    expect_identical(unname(as.vector(-e$table[["i8"]])), -i8)
    expect_equal(unname(as.vector(e$table[["u8"]] + 0L)), c(255L, 1L, NA))
    expect_equal(sum(e$table[["u8"]] * 2L, na.rm = TRUE), 512)
    expect_identical(unname(coltypes(e$table)[c("u8", "i8")]), c("integer", "integer"))
    expect_type(as.vector(e$table[["u8"]]), "integer")
    # a comparison still reads the file's statistics
    expect_identical(unname(as.vector(e$table[["u8"]] > 100L)), u8 > 100L)
    # 16 bits, past what 16 bits hold
    path <- tempfile(fileext = ".parquet")
    on.exit(unlink(path), add = TRUE)
    arrow::write_parquet(arrow::arrow_table(
        id = c("a", "b"), i16 = arrow::Array$create(c(300L, -300L), arrow::int16()),
        u16 = arrow::Array$create(c(60000L, 2L), arrow::uint16())), path)
    x <- DuckDBDataFrame(path, keycol = "id")
    expect_identical(unname(as.vector(x[["i16"]] * x[["i16"]])), c(300L, -300L) * c(300L, -300L))
    expect_identical(unname(as.vector(x[["u16"]] + 10000L)), c(70000L, 10002L))
})

test_that("a 64 bit integer past 2^53 is read and compared exactly", {
    e <- .int_edges()
    on.exit(unlink(e$path))
    big <- as.vector(e$table[["i64"]])
    expect_s3_class(big, "integer64")
    expect_identical(as.character(big), c("9007199254740993", "-9007199254740993", "3"))
    expect_identical(as.character(as.vector(e$table[["i64"]] + 1L)),
                     c("9007199254740994", "-9007199254740992", "4"))
    expect_identical(as.character(sum(e$table[["i64"]])), "3")
    expect_identical(unname(as.vector(e$table[["i64"]] > 9007199254740992)),
                     c(TRUE, FALSE, FALSE))
})
