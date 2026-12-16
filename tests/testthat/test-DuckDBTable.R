# Tests the basic functions of a DuckDBTable.
# library(testthat); library(DuckDBDataFrame); source("setup.R"); source("test-DuckDBTable.R")

test_that("basic methods work as expected for a DuckDBTable", {
    # esoph dataset
    tbl <- DuckDBTable(esoph_parquet, datacols = c("ncases", "ncontrols"), keycols = c("agegp", "alcgp", "tobgp"))
    checkDuckDBTable(tbl, esoph_df)

    tbl <- DuckDBTable(esoph_parquet, datacols = c("ncases", "ncontrols"), keycols = list("agegp" = NULL, "alcgp" = levels(esoph[["alcgp"]]), "tobgp" = NULL))
    checkDuckDBTable(tbl, esoph_df)

    tbl <- DuckDBTable(esoph_parquet, datacols = c("ncases", "ncontrols"),
                            keycols = list("agegp" = levels(esoph[["agegp"]]), "alcgp" = levels(esoph[["alcgp"]]), "tobgp" = levels(esoph[["tobgp"]])))
    checkDuckDBTable(tbl, esoph_df)

    # infert dataset
    tbl <- DuckDBTable(infert_parquet)
    checkDuckDBTable(tbl, infert)

    tbl <- DuckDBTable(infert_parquet, datacols = colnames(infert))
    checkDuckDBTable(tbl, infert)

    # mtcars dataset
    tbl <- DuckDBTable(mtcars_parquet, datacols = colnames(mtcars), keycols = "model")
    checkDuckDBTable(tbl, mtcars_df)

    tbl <- DuckDBTable(mtcars_parquet, datacols = head(colnames(mtcars)), keycols = "model")
    checkDuckDBTable(tbl, mtcars_df[, 1:7])

    # titanic dataset
    tbl <- DuckDBTable(titanic_parquet, datacols = "fate", keycols = c("Class", "Sex", "Age", "Survived"))
    checkDuckDBTable(tbl, titanic_df)
})

test_that("Case-sensitive column names work as expected for a DuckDBTable", {
    tbl <- DuckDBTable(case_sensitive_path, datacols = c("id", "ID"))
    checkDuckDBTable(tbl, case_sensitive_df)

    tbl <- DuckDBTable(case_sensitive_path, datacols = "id", keycols = "ID")
    checkDuckDBTable(tbl, data.frame(ID_1 = LETTERS, id = letters))
})

test_that("keycols names can be modified for a DuckDBTable", {
    tbl <- DuckDBTable(esoph_parquet, datacols = c("ncases", "ncontrols"),
                       keycols = list("agegp" = levels(esoph[["agegp"]]), "alcgp" = levels(esoph[["alcgp"]]), "tobgp" = levels(esoph[["tobgp"]])))
    expect_identical(nkey(tbl), 3L)
    expect_identical(keynames(tbl), c("agegp", "alcgp", "tobgp"))
    expect_identical(keydimnames(tbl), lapply(esoph[, c("agegp", "alcgp", "tobgp")], levels))

    copy <- tbl
    replacement <- vector("list", 3L)
    for (i in seq_along(replacement)) {
        replacement[[i]] <- head(letters, nlevels(esoph[[i]]))
    }
    keydimnames(copy) <- replacement
    expect_identical(keydimnames(copy), setNames(replacement, c("agegp", "alcgp", "tobgp")))

    copy <- tbl
    names(replacement) <- c("agegp", "alcgp", "tobgp")
    keydimnames(copy) <- replacement
    expect_identical(keydimnames(copy), replacement)

    copy <- tbl
    replacement <- list(agegp = levels(esoph$agegp),
                        alcgp = head(LETTERS, nlevels(esoph$alcgp)),
                        tobgp = head(levels(esoph$tobgp)))
    keydimnames(copy) <- replacement["alcgp"]
    expect_identical(keydimnames(copy), replacement)
})

test_that("datacols columns of a DuckDBTable can be cast to a different type", {
    tbl <- DuckDBTable(esoph_parquet, datacols = c("ncases", "ncontrols"), keycols = c("agegp", "alcgp", "tobgp"))
    checkDuckDBTable(tbl, esoph_df)
    expect_identical(coltypes(tbl), c("ncases" = "double", "ncontrols" = "double"))

    coltypes(tbl) <- c("ncases" = "integer", "ncontrols" = "integer")
    checkDuckDBTable(tbl, esoph_df)
    expect_identical(coltypes(tbl), c("ncases" = "integer", "ncontrols" = "integer"))

    tbl <- DuckDBTable(esoph_parquet, datacols = c("ncases", "ncontrols"),
                       keycols = c("agegp", "alcgp", "tobgp"),
                       type = c("ncases" = "integer", "ncontrols" = "integer"))
    checkDuckDBTable(tbl, esoph_df)
    expect_is(as.data.frame(tbl)[["ncases"]], "integer")
    expect_is(as.data.frame(tbl)[["ncontrols"]], "integer")
})

test_that("coltypes() is unaffected by .get_duckdb_schema()'s cache", {
    releaseDuckDBConn()
    on.exit(releaseDuckDBConn(), add = TRUE)

    tbl <- DuckDBTable(esoph_parquet, datacols = c("ncases", "ncontrols"),
                       keycols = c("agegp", "alcgp", "tobgp"))
    expected <- c("ncases" = "double", "ncontrols" = "double")

    # repeated calls must all agree, whether served from cache or not
    for (i in 1:3) {
        expect_identical(coltypes(tbl), expected)
    }

    # a DIFFERENT DuckDBTable (different 'datacols') must not pick up a
    # stale cache entry keyed on the first table's schema
    tbl2 <- DuckDBTable(esoph_parquet, datacols = "ncases",
                        keycols = c("agegp", "alcgp", "tobgp"))
    expect_identical(coltypes(tbl2), c("ncases" = "double"))
    # and the first table's own coltypes() must still be correct afterwards
    expect_identical(coltypes(tbl), expected)

    # recasting ncases to integer creates a new DuckDBTable with a DIFFERENT
    # 'datacols' expression (wrapped in as.integer()); the cache must not
    # confuse it with the original double-typed table
    coltypes(tbl) <- c("ncases" = "integer", "ncontrols" = "integer")
    expect_identical(coltypes(tbl), c("ncases" = "integer", "ncontrols" = "integer"))
})

test_that("DuckDBTable column names can be modified", {
    tbl <- DuckDBTable(mtcars_parquet, datacols = colnames(mtcars), keycols = "model")
    replacements <- sprintf("COL%d", seq_len(ncol(tbl)))
    colnames(tbl) <- replacements
    expected <- mtcars_df 
    colnames(expected)[-1L] <- replacements
    checkDuckDBTable(tbl, expected)
})

test_that("nonzero functions work for DuckDBTable", {
    tbl <- DuckDBTable(esoph_parquet, datacols = c("ncases", "ncontrols"), keycols = c("agegp", "alcgp", "tobgp"))
    expected <- cbind(esoph_df[1:3], data.frame(lapply(esoph_df[4:5], is_nonzero)))
    checkDuckDBTable(is_nonzero(tbl), expected)
    expect_equal(nzcount(tbl), sum(expected[, 4:5]))
})

test_that("DuckDBTable can be bound across columns", {
    tbl <- DuckDBTable(mtcars_parquet, datacols = colnames(mtcars), keycols = "model")

    # Same path, we get another PDF.
    checkDuckDBTable(cbind(tbl, foo=tbl[,"carb"]), cbind(mtcars_df, foo=mtcars[["carb"]]))

    # Duplicate names causes unique renaming.
    expected <- cbind(mtcars_df, mtcars)
    colnames(expected) <- make.unique(colnames(expected), sep="_")
    checkDuckDBTable(cbind(tbl, tbl), expected)

    # Duplicate names causes unique renaming.
    expected <- cbind(mtcars_df, carb=mtcars[,"carb"])
    colnames(expected) <- make.unique(colnames(expected), sep="_")
    checkDuckDBTable(cbind(tbl, carb=tbl[,"carb"]), expected)
})

test_that("DuckDBTable can be bound across rows when row-number-keyed", {
    a <- DuckDBTable(mtcars_parquet)
    b <- DuckDBTable(mtcars_parquet)

    expected <- rbind(mtcars_df, mtcars_df)
    checkDuckDBTable(rbind(a, b), expected)

    expected3 <- rbind(mtcars_df, mtcars_df, mtcars_df)
    checkDuckDBTable(rbind(a, b, a), expected3)

    keyed <- DuckDBTable(mtcars_parquet, datacols = colnames(mtcars), keycols = "model")
    expect_error(rbind(keyed, keyed), "keycols")
    expect_error(rbind(a, keyed), "keycols")
})

test_that("Arith methods work as expected for a DuckDBTable", {
    tbl <- DuckDBTable(mtcars_parquet, datacols = colnames(mtcars), keycols = "model")

    checkDuckDBTable(tbl + sqrt(tbl), cbind(model = rownames(mtcars), mtcars + sqrt(mtcars)))
    checkDuckDBTable(+ tbl, cbind(model = rownames(mtcars), + mtcars))
    checkDuckDBTable(tbl - tbl[,"carb"], cbind(model = rownames(mtcars), mtcars - mtcars[, "carb"]))
    checkDuckDBTable(- tbl, cbind(model = rownames(mtcars), - mtcars))
    checkDuckDBTable(tbl * 1L, cbind(model = rownames(mtcars), mtcars * 1L))
    checkDuckDBTable(tbl / 3.14, cbind(model = rownames(mtcars), mtcars / 3.14))
    checkDuckDBTable(sqrt(tbl) ^ tbl, cbind(model = rownames(mtcars), sqrt(mtcars) ^ mtcars))
    checkDuckDBTable(tbl[,"carb"] %% tbl, cbind(model = rownames(mtcars), mtcars[, "carb"] %% mtcars))
    checkDuckDBTable(3.14 %/% tbl, cbind(model = rownames(mtcars), 3.14 %/% mtcars))
})

test_that("Compare methods work as expected for a DuckDBTable", {
    tbl <- DuckDBTable(titanic_parquet, datacols = "fate", keycols = c("Class", "Sex", "Age", "Survived"))

    checkDuckDBTable(tbl == sqrt(tbl), cbind(titanic_df[,1:4], fate = titanic_df$fate == sqrt(titanic_df$fate)))
    checkDuckDBTable(tbl > 1L, cbind(titanic_df[,1:4], fate = titanic_df$fate > 1L))
    checkDuckDBTable(tbl < 3.14, cbind(titanic_df[,1:4], fate = titanic_df$fate < 3.14))
    checkDuckDBTable(1L != tbl, cbind(titanic_df[,1:4], fate = 1L != titanic_df$fate))
    checkDuckDBTable(3.14 <= tbl, cbind(titanic_df[,1:4], fate = 3.14 <= titanic_df$fate))
    checkDuckDBTable(tbl >= sqrt(tbl), cbind(titanic_df[,1:4], fate = titanic_df$fate >= sqrt(titanic_df$fate)))
})

test_that("Logic methods work as expected for a DuckDBTable", {
    tbl <- DuckDBTable(titanic_parquet, datacols = "fate", keycols = c("Class", "Sex", "Age", "Survived"))

    ## "&"
    x <- tbl > 70
    y <- tbl < 4000
    checkDuckDBTable(x & y, cbind(titanic_df[,1:4], fate = titanic_df$fate > 70 & titanic_df$fate < 4000))

    ## "|"
    x <- tbl > 70
    y <- sqrt(tbl) > 0
    checkDuckDBTable(x | y, cbind(titanic_df[,1:4], fate = titanic_df$fate > 70 | sqrt(titanic_df$fate) > 0))

    ## "!"
    x <- tbl > 70
    checkDuckDBTable(!x, cbind(titanic_df[,1:4], fate = !(titanic_df$fate > 70)))
})

test_that("Special numeric functions work as expected for a DuckDBTable", {
    tbl <- DuckDBTable(special_path, datacols = "x", keycols = list(id = letters[1:4]))

    expected <- as.data.frame(tbl)
    expected$x <- is.finite(expected$x)
    checkDuckDBTable(is.finite(tbl), expected)

    expected <- as.data.frame(tbl)
    expected$x <- is.infinite(expected$x)
    checkDuckDBTable(is.infinite(tbl), expected)

    expected <- as.data.frame(tbl)
    expected$x <- is.nan(expected$x)
    checkDuckDBTable(is.nan(tbl), expected)
})

test_that("is.na/anyNA work as expected for a single-column DuckDBTable", {
    tbl <- DuckDBTable(special_path, datacols = "x", keycols = list(id = letters[1:4]))

    expected <- as.data.frame(tbl)
    expected$x <- is.na(expected$x)
    checkDuckDBTable(is.na(tbl), expected)

    expect_identical(anyNA(tbl), anyNA(as.data.frame(tbl)[["x"]]))
})

test_that("is.na/anyNA work as expected for a multi-column DuckDBTable", {
    test_df <- data.frame(
        id = 1:5,
        v = c(1, NA, 3, NA, 5),
        w = c(NA, 2, 3, 4, NA)
    )
    test_path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(test_df, test_path)
    on.exit(unlink(test_path), add = TRUE)

    tbl <- DuckDBTable(test_path, datacols = c("v", "w"), keycols = "id")

    expected <- as.data.frame(tbl)
    expected$v <- is.na(expected$v)
    expected$w <- is.na(expected$w)
    checkDuckDBTable(is.na(tbl), expected)

    expect_true(anyNA(tbl))

    no_na <- DuckDBTable(mtcars_parquet, datacols = c("mpg", "cyl"), keycols = "model")
    expect_false(anyNA(no_na))
})

test_that("Summary methods work as expected for a DuckDBTable", {
    tbl <- DuckDBTable(titanic_parquet, datacols = "fate", keycols = c("Class", "Sex", "Age", "Survived"))
    expect_identical(max(tbl), max(as.data.frame(tbl)[["fate"]]))
    expect_identical(min(tbl), min(as.data.frame(tbl)[["fate"]]))
    expect_identical(range(tbl), range(as.data.frame(tbl)[["fate"]]))
    expect_equal(prod(tbl), prod(as.data.frame(tbl)[["fate"]]))
    expect_equal(sum(tbl), sum(as.data.frame(tbl)[["fate"]]))
    expect_identical(any(tbl == 0L), any(as.data.frame(tbl)[["fate"]] == 0L))
    expect_identical(all(tbl == 0L), all(as.data.frame(tbl)[["fate"]] == 0L))
})

test_that("Other aggregate methods work as expected for a DuckDBTable", {
    tbl <- DuckDBTable(titanic_parquet, datacols = "fate", keycols = c("Class", "Sex", "Age", "Survived"))
    expect_equal(mean(tbl), mean(as.data.frame(tbl)[["fate"]]))
    expect_equal(median(tbl), median(as.data.frame(tbl)[["fate"]]))
    expect_equal(var(tbl), var(as.data.frame(tbl)[["fate"]]))
    expect_equal(sd(tbl), sd(as.data.frame(tbl)[["fate"]]))
    expect_equal(mad(tbl), mad(as.data.frame(tbl)[["fate"]]))
    expect_equal(mad(tbl, constant = 1), mad(as.data.frame(tbl)[["fate"]], constant = 1))

    expect_equal(quantile(tbl), quantile(as.data.frame(tbl)[["fate"]]))
    expect_equal(quantile(tbl, probs = seq(0, 1, by = 0.05)), quantile(as.data.frame(tbl)[["fate"]], probs = seq(0, 1, by = 0.05)))
    expect_equal(quantile(tbl, names = FALSE), quantile(as.data.frame(tbl)[["fate"]], names = FALSE))
    expect_equal(quantile(tbl, type = 1), quantile(as.data.frame(tbl)[["fate"]], type = 1))

    expect_equal(IQR(tbl), IQR(as.data.frame(tbl)[["fate"]]))
    expect_equal(IQR(tbl, type = 1), IQR(as.data.frame(tbl)[["fate"]], type = 1))

    tbl <- DuckDBTable(mtcars_parquet, datacols = c("cyl", "vs", "am", "gear", "carb"), keycols = "model")
    expect_equal(table(tbl), table(as.data.frame(tbl)[-ncol(as.data.frame(tbl))]))
})

test_that("table method handles NA values correctly", {
    # Create test data with NA values
    test_df <- data.frame(
        id = 1:10,
        category = c("A", "B", NA, "A", "B", "C", NA, "A", "B", "C"),
        value = c(1, 2, 3, 1, 2, 1, 2, 3, 1, NA)
    )
    test_path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(test_df, test_path)
    on.exit(unlink(test_path), add = TRUE)

    # Test single column with NAs
    tbl <- DuckDBTable(test_path, datacols = "category", keycols = "id")
    result <- table(tbl)

    # as in base R, a missing value is not counted unless useNA says so
    expect_false(anyNA(names(result)))
    expect_equal(sum(result), sum(!is.na(test_df$category)))
    expect_equal(result[["A"]], 3L)
    expect_equal(result[["B"]], 3L)
    expect_equal(result[["C"]], 2L)
    expect_setequal(names(result), c("A", "B", "C"))

    counted <- table(tbl, useNA = "ifany")
    expect_equal(sum(counted), nrow(test_df))
    expect_identical(names(counted), c("A", "B", "C", NA))
    expect_identical(as.vector(counted), as.vector(table(test_df$category, useNA = "ifany")))
    # a string that reads "<NA>" is a value, not a missing one
    lit <- data.frame(id = 1:4, s = c("<NA>", NA, NA, "<NA>"))
    lit_path <- tempfile(fileext = ".parquet")
    arrow::write_parquet(lit, lit_path)
    on.exit(unlink(lit_path), add = TRUE)
    lit_tbl <- DuckDBTable(lit_path, datacols = "s", keycols = "id")
    expect_identical(as.vector(table(lit_tbl, useNA = "ifany")), c(2L, 2L))
    expect_identical(unname(dimnames(table(lit_tbl, useNA = "ifany"))), list(c("<NA>", NA)))
})

test_that("Character methods work as expected for a DuckDBTable", {
    tbl <- DuckDBTable(penguins_raw_path, datacols = c("studyName", "Species", "Region"))
    penguins <- penguins_raw[, c("studyName", "Species", "Region")]

    checkDuckDBTable(nchar(tbl), endoapply(penguins, nchar))
    checkDuckDBTable(tolower(tbl), endoapply(penguins, tolower))
    checkDuckDBTable(toupper(tbl), endoapply(penguins, toupper))
    checkDuckDBTable(chartr("aeiou", "12345", tbl), endoapply(penguins, chartr, old = "aeiou", new = "12345"))
    checkDuckDBTable(substr(tbl, 1, 1), endoapply(penguins, substr, 1, 1))
    checkDuckDBTable(substring(tbl, 1, 1), endoapply(penguins, substring, 1, 1))
    checkDuckDBTable(grepl("a", tbl), endoapply(penguins, grepl, pattern = "a"))
    checkDuckDBTable(grepl("a", tbl, fixed = TRUE), endoapply(penguins, grepl, pattern = "a", fixed = TRUE))
    checkDuckDBTable(sub("a", "X", tbl), endoapply(penguins, sub, pattern = "a", replacement = "X"))
    checkDuckDBTable(gsub("a", "X", tbl), endoapply(penguins, gsub, pattern = "a", replacement = "X"))
    checkDuckDBTable(startsWith(tbl, "a"), endoapply(penguins, startsWith, prefix = "a"))
    checkDuckDBTable(endsWith(tbl, "z"), endoapply(penguins, endsWith, suffix = "z"))
    checkDuckDBTable(paste2(tbl, tbl), as.data.frame(mapply(paste2, penguins, penguins)))
    checkDuckDBTable(paste2(tbl, " suffix"), endoapply(penguins, paste2, y = " suffix"))
    checkDuckDBTable(paste2("prefix ", tbl), endoapply(penguins, paste2, x = "prefix "))
})

test_that("Variadic character methods work as expected for a DuckDBTable", {
    tbl <- DuckDBTable(penguins_raw_path, datacols = c("studyName", "Species", "Region"))
    penguins <- penguins_raw[, c("studyName", "Species", "Region")]

    checkDuckDBTable(paste(tbl, tbl), as.data.frame(mapply(paste, penguins, penguins)))
    checkDuckDBTable(paste(tbl, tbl, sep = "-"), as.data.frame(mapply(paste, penguins, penguins, MoreArgs = list(sep = "-"))))
    checkDuckDBTable(paste(tbl, tbl, tbl), as.data.frame(mapply(paste, penguins, penguins, penguins)))
})

test_that("Variadic numeric methods work as expected for a DuckDBTable", {
    tbl <- DuckDBTable(penguins_raw_path, datacols = c("Culmen Length (mm)", "Culmen Depth (mm)", "Flipper Length (mm)"))
    penguins <- penguins_raw[, c("Culmen Length (mm)", "Culmen Depth (mm)", "Flipper Length (mm)")]

    checkDuckDBTable(pmax(tbl, tbl), as.data.frame(mapply(pmax, penguins, penguins)))
    checkDuckDBTable(pmin(tbl, tbl), as.data.frame(mapply(pmin, penguins, penguins)))
    checkDuckDBTable(pmax(tbl, tbl, tbl), as.data.frame(mapply(pmax, penguins, penguins, penguins)))
    checkDuckDBTable(pmin(tbl, tbl, tbl), as.data.frame(mapply(pmin, penguins, penguins, penguins)))
})

test_that("a directory with sibling files is still readable", {
    skip_if_not_installed("arrow")
    # A resource directory may legitimately carry non-parquet siblings
    # (_SUCCESS, _common_metadata, a README). Requiring EVERY file to be
    # parquet left such a directory unwrapped, to be resolved as a catalog
    # table name, failing with a leaked SQL parser error naming the path.
    dir <- tempfile(); dir.create(dir)
    on.exit(unlink(dir, recursive = TRUE), add = TRUE)
    arrow::write_parquet(data.frame(v = 1:3), file.path(dir, "part-0.parquet"))

    expect_identical(nrow(as.data.frame(DuckDBDataFrame(dir))), 3L)

    writeLines("notes", file.path(dir, "README.txt"))
    file.create(file.path(dir, "_SUCCESS"))
    expect_identical(nrow(as.data.frame(DuckDBDataFrame(dir))), 3L)

    # nested (hive-style) parts still resolve, siblings and all
    dir.create(file.path(dir, "sub"))
    arrow::write_parquet(data.frame(v = 4L), file.path(dir, "sub", "p.parquet"))
    expect_identical(nrow(as.data.frame(DuckDBDataFrame(dir))), 4L)

    # a mixed .parquet/.pq directory is read from both
    arrow::write_parquet(data.frame(v = 5:6), file.path(dir, "part-1.pq"))
    expect_identical(nrow(as.data.frame(DuckDBDataFrame(dir))), 6L)
})

test_that("a directory marked _INCOMPLETE is refused explicitly", {
    skip_if_not_installed("arrow")
    # Protection against reading a half-written resource must not depend on
    # the all()/any() wrap test above: that is what previously enforced it,
    # as a side effect.
    dir <- tempfile(); dir.create(dir)
    on.exit(unlink(dir, recursive = TRUE), add = TRUE)
    arrow::write_parquet(data.frame(v = 1:3), file.path(dir, "part-0.parquet"))
    file.create(file.path(dir, "_INCOMPLETE"))

    expect_error(DuckDBDataFrame(dir), "marked incomplete")

    # removing the marker makes it readable again
    unlink(file.path(dir, "_INCOMPLETE"))
    expect_identical(nrow(as.data.frame(DuckDBDataFrame(dir))), 3L)
})

test_that("integer keys farther apart than .Machine$integer.max stay two ranges", {
    skip_if_not_installed("arrow")
    # diff() of these keys is NA, and which(NA) used to drop the break, so the
    # two keys became one BETWEEN and a row lying between them was kept too.
    id <- c(-2147483647L, 0L, 2147483647L)
    df <- data.frame(id = id, value = c(1, 2, 3))
    tf <- tempfile(fileext = ".parquet")
    on.exit(unlink(tf), add = TRUE)
    arrow::write_parquet(df, tf)

    ends <- c(id[1L], id[3L])
    ranges <- DuckDBDataFrame:::.find_contiguous_ranges(ends)
    expect_identical(ranges, list(c(ends[1L], ends[1L]), c(ends[2L], ends[2L])))
    # a pair that really is contiguous, up against the top of the integer range
    expect_length(DuckDBDataFrame:::.find_contiguous_ranges(c(2147483646L, 2147483647L)), 1L)

    tbl <- DuckDBTable(tf, datacols = "value", keycols = list(id = ends))
    expect_identical(sort(as.data.frame(tbl)$value), c(1, 3))

    i64 <- bit64::as.integer64(c("-9223372036854775807", "0", "9223372036854775807"))
    expect_length(DuckDBDataFrame:::.find_contiguous_ranges(i64[c(1L, 3L)]), 2L)
    top <- bit64::as.integer64(c("9223372036854775806", "9223372036854775807"))
    expect_length(DuckDBDataFrame:::.find_contiguous_ranges(top), 1L)
})

test_that("a small number of contiguous key ranges still uses the range filter correctly", {
    skip_if_not_installed("arrow")
    n <- 100L
    df <- data.frame(id = seq_len(n), value = as.numeric(seq_len(n)))
    tf <- tempfile(fileext = ".parquet")
    on.exit(unlink(tf), add = TRUE)
    arrow::write_parquet(df, tf)

    # 5 small contiguous ranges, well under both the ratio heuristic and
    # .KEY_FILTER_JOIN_THRESHOLD -- confirms the ordinary range-filter path
    # (unaffected by the new absolute cap) still returns correct results.
    set <- c(1:3, 10:12, 20:25, 50, 90:95)
    tbl <- DuckDBTable(tf, datacols = "value", keycols = list(id = set))
    got <- as.data.frame(tbl)
    expect_setequal(got$value, as.numeric(set))
})

test_that(".filter_tblconn() falls back to a join instead of an unbounded range-filter tree for a large, clustered key subset", {
    skip_if_not_installed("arrow")
    # Reproduces the shape of issue #3: a moderately-clustered (not purely
    # random) real-world key subset can satisfy the OLD ratio-only heuristic
    # (length(ranges) <= max(10, k/10)) with thousands of ranges, which
    # .build_range_filter() then combines via an unbounded
    # Reduce(call("|", ...)) -- a call tree deep enough to overflow R's
    # C-level node stack when walked by dbplyr's SQL translation (confirmed
    # directly: dbplyr::translate_sql_() on a comparably deep OR-tree fails
    # with "evaluation nested too deeply" well under this test's scale, and a
    # much deeper tree segfaults outright via plain deparse()).
    #
    # 2000 blocks of 10 contiguous ids each (separated by gaps so they don't
    # merge into fewer, larger ranges) gives exactly 2000 ranges from a
    # 20000-key subset: 2000 <= max(10, 20000/10) = 2000 satisfies the OLD
    # ratio check, while 2000 > .KEY_FILTER_JOIN_THRESHOLD (256) is exactly
    # the case the new absolute cap must catch.
    block_size <- 10L
    gap <- 5L
    n_blocks <- 2000L
    block_starts <- seq(1L, by = block_size + gap, length.out = n_blocks)
    set <- unlist(lapply(block_starts, function(s) seq.int(s, s + block_size - 1L)))
    expect_identical(length(set), 20000L)
    expect_identical(length(DuckDBDataFrame:::.find_contiguous_ranges(set)), 2000L)

    n <- max(set)
    df <- data.frame(id = seq_len(n), value = as.numeric(seq_len(n)))
    tf <- tempfile(fileext = ".parquet")
    on.exit(unlink(tf), add = TRUE)
    arrow::write_parquet(df, tf)

    tbl <- DuckDBTable(tf, datacols = "value", keycols = list(id = set))
    got <- NULL
    expect_no_error(got <- as.data.frame(tbl))
    expect_setequal(got$value, as.numeric(set))
})

test_that("a row_number-keyed table and column accept logical row subscripts", {
    skip_if_not_installed("arrow")
    df <- data.frame(a = 1:6, b = letters[1:6])
    tf <- tempfile(fileext = ".parquet")
    on.exit(unlink(tf), add = TRUE)
    arrow::write_parquet(df, tf)
    ddf <- DuckDBDataFrame(tf)
    expect_true(DuckDBDataFrame:::has_row_number(ddf))

    keep <- c(TRUE, FALSE, TRUE, TRUE, FALSE, FALSE)
    expect_equal(as.data.frame(ddf[keep, ])$a, df$a[keep])
    expect_equal(as.data.frame(ddf[keep, ])$b, df$b[keep])

    col <- ddf$a
    expect_equal(unname(as.vector(col[keep])), df$a[keep])
    expect_equal(unname(as.vector(col[TRUE])), df$a)
    expect_length(col[rep(FALSE, 6L)], 0L)

    expect_error(col[c(TRUE, NA, rep(FALSE, 4L))], "no NAs")
    expect_error(col[c(TRUE, FALSE)], "length 1 or nrow")
    expect_error(col[c("a", "b")], "numeric or logical")
})

test_that("numeric and logical subscripts on a row_number-keyed table are row positions, also after a prior subset", {
    skip_if_not_installed("arrow")
    df <- data.frame(a = 10L * (1:10), b = letters[1:10])
    tf <- tempfile(fileext = ".parquet")
    on.exit(unlink(tf), add = TRUE)
    arrow::write_parquet(df, tf)
    ddf <- DuckDBDataFrame(tf)

    idx <- c(2L, 3L, 5L, 7L, 8L, 10L)
    s <- ddf[idx, ]
    ref <- df[idx, ]
    # the keys keep the original row numbers, so rownames are preserved ...
    expect_identical(as.character(rownames(s)), rownames(ref))
    # ... but a further subscript counts the rows of 's', as for a data.frame
    for (sub in list(c(1L, 4L), c(TRUE, FALSE, FALSE, TRUE, FALSE, FALSE))) {
        r <- s[sub, ]
        expect_equal(as.data.frame(r)$a, ref[sub, "a"])
        expect_identical(as.character(rownames(r)), rownames(ref[sub, ]))
    }
    r3 <- s[2:5, ][c(1L, 4L), ]
    expect_equal(as.data.frame(r3)$a, ref[2:5, ][c(1L, 4L), "a"])
    expect_identical(as.character(rownames(r3)), rownames(ref[2:5, ][c(1L, 4L), ]))

    col <- ddf$a[idx][c(2L, 5L)]
    expect_equal(unname(as.vector(col)), df$a[idx][c(2L, 5L)])

    # a later renumbering step still works after a positional subset
    f <- s[s$a > 30L, ]
    expect_equal(as.data.frame(f)$a, ref$a[ref$a > 30L])

    set.seed(1)
    for (t in 1:20) {
        d <- df
        x <- ddf
        for (lvl in 1:3) {
            n <- nrow(d)
            if (n < 2L) break
            if (runif(1) < 0.5) {
                p <- sort(sample.int(n, sample.int(n - 1L, 1L)))
            } else {
                p <- runif(n) < 0.6
                if (!any(p)) p[1L] <- TRUE
            }
            d <- d[p, , drop = FALSE]
            x <- x[p, ]
        }
        expect_equal(as.data.frame(x)$a, d$a)
        expect_identical(as.character(rownames(x)), rownames(d))
    }
})

test_that("a subset of integer keys that is not a range is bounded by its smallest and largest key", {
    skip_if_not_installed("arrow")
    n <- 3000L
    f <- tempfile(fileext = ".parquet")
    on.exit(unlink(f))
    arrow::write_parquet(data.frame(id = seq_len(n), v = as.numeric(seq_len(n))), f,
                         chunk_size = 500L)
    x <- DuckDBTable(f, datacols = "v", keycols = list(id = seq_len(n)))
    render <- function(y) dbplyr::sql_render(tblconn(y))

    # an IN list (few keys, many ranges) and a join (more than the threshold)
    for (sel in list(seq(1000L, 2998L, by = 33L), seq(1000L, 2998L, by = 3L))) {
        y <- x[list(id = sel), , drop = FALSE]
        sql <- render(y)
        expect_match(sql, "BETWEEN 1000 AND", fixed = TRUE)
        expect_identical(as.numeric(as.data.frame(y)$v), as.numeric(sel))
    }

    # a set that is one range, or a few, keeps the filter that it had
    one <- render(x[list(id = 100:200), , drop = FALSE])
    expect_match(one, "BETWEEN 100 AND 200", fixed = TRUE)
    expect_false(grepl("AND (id BETWEEN", one, fixed = TRUE))
})

test_that("the bound on a set of keys leaves out nothing that the set holds", {
    skip_if_not_installed("arrow")
    f <- tempfile(fileext = ".parquet")
    on.exit(unlink(f))
    arrow::write_parquet(data.frame(id = 1:400, v = as.numeric(1:400)), f)
    x <- DuckDBTable(f, datacols = "v", keycols = list(id = 1:400))
    sel <- c(seq(5L, 395L, by = 2L), 400L)
    y <- x[list(id = sel), , drop = FALSE]
    expect_identical(sort(as.numeric(as.data.frame(y)$v)), as.numeric(sort(sel)))
})

test_that("a subset of keys that are not integers has no bound", {
    skip_if_not_installed("arrow")
    f <- tempfile(fileext = ".parquet")
    on.exit(unlink(f))
    ids <- sprintf("k%03d", 1:400)
    arrow::write_parquet(data.frame(id = ids, v = as.numeric(1:400)), f)
    x <- DuckDBTable(f, datacols = "v", keycols = list(id = ids))
    y <- x[list(id = ids[seq(2L, 399L, by = 3L)]), , drop = FALSE]
    expect_false(grepl("BETWEEN", dbplyr::sql_render(tblconn(y)), fixed = TRUE))
    expect_identical(nrow(as.data.frame(y)), length(seq(2L, 399L, by = 3L)))
})

test_that("the names of keydimnames<- are the key columns, and a name that is not one says so", {
    tbl <- DuckDBTable(esoph_parquet, datacols = c("ncases", "ncontrols"),
                       keycols = list("agegp" = levels(esoph[["agegp"]]), "alcgp" = levels(esoph[["alcgp"]])))
    expect_error(keydimnames(tbl) <- list(gene = c("a", "b")),
                 "'gene' is not one of them")
    expect_error(keydimnames(tbl) <- list(gene = "a", barcode = "b"),
                 "'gene', 'barcode' are not one of them")
    err <- tryCatch(keydimnames(tbl) <- list(agegp = letters[1:6], gene = "x"), error = identity)
    expect_match(conditionMessage(err), "key columns of the object, 'agegp', 'alcgp'")
    expect_match(conditionMessage(err), "cannot be changed here")
    # the names that are key columns are accepted, in any order
    copy <- tbl
    keydimnames(copy) <- list(alcgp = letters[1:4], agegp = LETTERS[1:6])
    expect_identical(keydimnames(copy)$alcgp, letters[1:4])
    expect_identical(keydimnames(copy)$agegp, LETTERS[1:6])
})
