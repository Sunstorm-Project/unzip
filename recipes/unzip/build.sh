PKG_CODE="SSTunzip"
VERSION="6.0"
URL="https://downloads.sourceforge.net/infozip/unzip60.tar.gz"
SHA256="036d96991646d0449ed0aa952e4fbe21b476ce994abc276e49d30e686708bd37"

build_unzip() {
    banner "Building: unzip ${VERSION}"
    local dest="${STAGING}/unzip"
    rm -rf "$dest" "${WORK}/unzip60"

    download "${URL}" "${SOURCES}/unzip60.tar.gz"
    verify_sha256 "${SOURCES}/unzip60.tar.gz" "${SHA256}"
    cd "$WORK" && tar xf "${SOURCES}/unzip60.tar.gz"

    cd "${WORK}/unzip60"

    # UPSTREAM BUG (unzip 6.0): unix/Makefile's generic_gcc target body
    # resets CC to a hardcoded `gcc`:
    #     generic_gcc:
    #         $(MAKE) $(MAKEF) generic CC=gcc IZ_BZIP2="$(IZ_BZIP2)"
    # This OVERRIDES any CC we pass on the outer make command line, so
    # configure probes + actual compiles both run with bare `gcc` (host
    # x86) instead of our cross compiler-plus-flags chain.  configure
    # probes fail → sets -DNO_DIR -DNO_ERRNO, which conflicts with the
    # real <dirent.h> when the main compile runs with the cross compiler.
    #
    # Fix: drop the CC reset in the generic_gcc rule body so our outer
    # CC (with -std=gnu89, -Wno-implicit-*, --sysroot=...) propagates.
    # Fail hard if the pattern drifts on a future unzip release.
    if ! grep -q 'generic CC=gcc' unix/Makefile; then
        log "WARNING: unzip generic_gcc pattern drift — upstream format changed"
        return 1
    fi
    sed -i 's|generic CC=gcc |generic |' unix/Makefile

    # UPSTREAM BUG (unzip 6.0): unix/unxcfg.h declares
    #   struct tm *gmtime();
    #   struct tm *localtime();
    # K&R-style as fallbacks. Modern <time.h> declares these as
    # `struct tm *(const time_t *)`; GCC 15 errors with "conflicting
    # types for 'gmtime'". Solaris 7 has proper time.h prototypes,
    # so the fallbacks are unwanted. Remove them.
    # Match both one-line (`   struct tm *gmtime(), *localtime();`) and
    # separate-line forms.  Upstream indents the one-line form with
    # leading whitespace, so allow that.  Delete any matching line.
    if grep -qE '^[[:space:]]*struct tm \*(gmtime|localtime)' unix/unxcfg.h; then
        sed -i -E '/^[[:space:]]*struct tm \*(gmtime|localtime)[^;]*;[[:space:]]*$/d' unix/unxcfg.h
    fi

    # unzip uses a non-standard Makefile build system.
    # The generic_gcc target invokes a sub-make, so pass overrides via
    # environment to ensure they propagate through both make levels.
    #
    # unzip 6.0 (2009) is deeply pre-C99 K&R code.  GCC 15 defaults to
    # C23 which rejects implicit int, K&R function definitions, etc.
    # Override the pipeline's default -std=gnu17 with -std=gnu89 so the
    # ancient source compiles cleanly.  The Solaris compat warnings are
    # already in COMMON_CFLAGS via SOLARIS7_COMPAT_FLAGS.
    local unzip_cflags="${COMMON_CFLAGS//-std=gnu17/-std=gnu89}"

    # unzip's generic_gcc -> generic target invokes unix/configure via the
    # `flags` Makefile target: `sh unix/configure "$(CC)" "$(CF_NOOPT)"`.
    # configure compiles conftest.c with `$CC $CFLAGS` (where $CFLAGS is
    # CF_NOOPT) to probe opendir(), utime(), memset() etc.  Without our
    # sysroot flags, every probe fails to find Solaris 7 headers and
    # configure emits -DNO_DIR -DZMEM -DNO_ERRNO, activating K&R fallbacks
    # in unix/unix.c that collide with the real <dirent.h>.
    #
    # unix/Makefile:51 defines  CF_NOOPT = -I. -I$(IZ_BZIP2) -DUNIX $(LOC)
    # and CF_NOOPT is both (a) the argument passed to configure for
    # conftest compilation AND (b) merged into CF for the main compile
    # (line 52: CF = $(CFLAGS) $(CF_NOOPT)).  We must preserve -I. so
    # the main compile finds unzip.h in the source root.  Prepend our
    # sysroot flags rather than replacing.
    local unzip_cf_noopt="-I. -DUNIX ${COMMON_CPPFLAGS} --sysroot=${SYSROOT}"
    # unzip's unix/configure (line 426) does `$CC -o conftest conftest.c`
    # for its opendir/closedir/memset/errno/utime probes — NO $CFLAGS
    # used, so CF_NOOPT can't rescue it.  The conftest source omits
    # #include <dirent.h> etc. and calls the functions via implicit
    # declaration, which GCC 15's C23 default refuses to compile.  The
    # probes fail, configure emits -DNO_DIR -DZMEM -DNO_ERRNO, and
    # unzip's K&R fallback shim conflicts with the real <dirent.h>.
    # Fold the lenient flags into $CC so every probe inherits them.
    local unzip_cc="${CC} -std=gnu89 -Wno-implicit-function-declaration -Wno-implicit-int --sysroot=${SYSROOT}"
    log "  Building unzip..."
    CC="${unzip_cc}" \
    LD="${unzip_cc}" \
    CF="${unzip_cflags} ${COMMON_CPPFLAGS} -DUNIX -I. -DNO_BCOPY_USE_MEMCPY -include strings.h" \
    CF_NOOPT="${unzip_cf_noopt}" \
    LF2="${COMMON_LDFLAGS} ${COMMON_LIBS}" \
    logged_make "${LOGS}/unzip-make.log" -f unix/Makefile generic_gcc \
        CC="${unzip_cc}" \
        LD="${unzip_cc}" \
        CF="${unzip_cflags} ${COMMON_CPPFLAGS} -DUNIX -I. -DNO_BCOPY_USE_MEMCPY -include strings.h" \
        CF_NOOPT="${unzip_cf_noopt}" \
        LF2="${COMMON_LDFLAGS} ${COMMON_LIBS}"

    log "  Installing unzip..."
    logged_make "${LOGS}/unzip-install.log" -f unix/Makefile install \
        prefix="${dest}${PREFIX}"

    pkg_staging "${PKG_CODE}" "${VERSION}" "${dest}" "${PACKAGES_DIR}/unzip"
}
