#!/usr/bin/env bash
# Compile un tmux statique par architecture dans dist/tmux/<arch>, embarqué ensuite dans l'agent.
# Usage : scripts/build-tmux.sh [x86_64] [aarch64]
set -euo pipefail
. "$(dirname "$0")/env.sh"

sources="$MERJA_ROOT/.toolchain/sources"
output="$MERJA_ROOT/dist/tmux"
mkdir -p "$sources" "$output"

# Nom, SHA-256 (recoupé avec les formules Homebrew), puis les adresses à essayer dans l'ordre. Un site peut répondre
# autre chose que le fichier : seul celui dont la somme est la bonne est gardé.
fetch() {
    local name="$1" sum="$2" file="$sources/${3##*/}" url
    shift 2
    for url in "" "$@"; do
        [ -z "$url" ] || curl -sSfL --retry 3 --max-time 180 -o "$file" "$url" || true
        if [ -f "$file" ]; then
            if echo "$sum  $file" | sha256sum -c --status -; then printf -v "$name" %s "$file"; return; fi
            echo "${url:-copie gardée} : $(stat -c %s "$file") octets, somme inattendue" >&2
            rm -f "$file"
        fi
    done
    echo "$name introuvable avec la bonne somme." >&2
    exit 1
}
fetch tmux fabf29af2d69e2760f3d07aed912f281907290a25ec4459e31e4b8cff154d0c9 \
    https://github.com/tmux/tmux/releases/download/3.8a/tmux-3.8a.tar.gz
fetch libevent f7e9383b8c0baa81b687e5b5eecc01beefaf1b19b64151d95ed61647fe7a315c \
    https://github.com/libevent/libevent/releases/download/release-2.1.13-stable/libevent-2.1.13-stable.tar.gz
fetch ncurses 355b4cbbed880b0381a04c46617b7656e362585d52e9cf84a67e2009b749ff11 \
    https://invisible-mirror.net/archives/ncurses/ncurses-6.6.tar.gz \
    https://ftp.gnu.org/gnu/ncurses/ncurses-6.6.tar.gz

build() (
    arch="$1"
    work="$MERJA_ROOT/.toolchain/build-tmux-$arch"
    prefix="$work/prefix"
    mkdir -p "$prefix"
    cd "$work"
    export CC="zig cc -target $arch-linux-musl" AR="zig ar" RANLIB="zig ranlib"
    export CFLAGS="-Os -ffunction-sections -fdata-sections -fno-sanitize=all"
    export CPPFLAGS="-I$prefix/include -I$prefix/include/ncursesw" LDFLAGS="-L$prefix/lib -static"
    host="$arch-linux-musl"
    # Une étape terminée est gardée tant que la compilation complète n'a pas réussi.
    if [ ! -f "$prefix/libs-ready" ]; then
    rm -rf ncurses-*/ libevent-*/
    tar xzf "$ncurses" && tar xzf "$libevent"
    cd "$work"/ncurses-*/
    ./configure --host="$host" --build="$(uname -m)-linux-gnu" --prefix="$prefix" --with-build-cc=gcc \
        --enable-widec --without-shared --without-debug --without-ada --without-cxx --without-manpages \
        --without-progs --without-tests --disable-db-install --disable-stripping \
        --with-default-terminfo-dir=/usr/share/terminfo \
        --with-terminfo-dirs=/etc/terminfo:/lib/terminfo:/usr/share/terminfo:/usr/lib/terminfo
    make -j3 libs && make install.libs install.includes
    cd "$work"/libevent-*/
    ./configure --host="$host" --prefix="$prefix" --disable-shared --disable-openssl --disable-mbedtls \
        --disable-samples --disable-libevent-regress --disable-debug-mode
    make -j3 && make install
    touch "$prefix/libs-ready"
    fi
    cd "$work" && rm -rf tmux-*/ && tar xzf "$tmux" && cd tmux-*/
    # L'archive contient l'analyseur déjà généré : yacc est exigé par configure, mais inutile.
    touch cmd-parse.c
    export YACC=false
    LIBEVENT_CORE_CFLAGS="-I$prefix/include" LIBEVENT_CORE_LIBS="-L$prefix/lib -levent_core" \
        LIBEVENT_CFLAGS="-I$prefix/include" LIBEVENT_LIBS="-L$prefix/lib -levent" \
        LIBNCURSESW_CFLAGS="-I$prefix/include/ncursesw" LIBNCURSESW_LIBS="-L$prefix/lib -lncursesw" \
        LIBTINFO_CFLAGS="-I$prefix/include/ncursesw" LIBTINFO_LIBS="-L$prefix/lib -lncursesw" \
        LDFLAGS="$LDFLAGS -Wl,--gc-sections -s" \
        ./configure --host="$host" --enable-static --disable-utf8proc --disable-jemalloc --disable-systemd
    make -j3
    install -m 755 tmux "$output/$arch"
)

[ $# -gt 0 ] || set -- x86_64 aarch64
status=0
declare -A jobs
for arch in "$@"; do
    build "$arch" >"$output/$arch.log" 2>&1 &
    jobs[$arch]=$!
done
for arch in "$@"; do
    if wait "${jobs[$arch]}"; then
        rm -rf "$output/$arch.log" "$MERJA_ROOT/.toolchain/build-tmux-$arch"
        echo "dist/tmux/$arch : $(sha256sum <"$output/$arch" | cut -c1-16)"
    else
        echo "échec pour $arch, voir dist/tmux/$arch.log" >&2
        status=1
    fi
done
exit $status
