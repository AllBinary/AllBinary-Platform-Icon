#!/usr/bin/env bash

# Checks the Icon files the Icon converter generated. Icon has its own converter (converter/icon, Icon Tier 3 2026-12-09: a
# copy of the Unicon own converter; Unicon's procedures, records, large integers, reals and lists are Icon's), so a project
# is one program like Unicon: the hand written runtime, the Icon sources of the dependencies (META-INF/icon/src of their
# jars) and this project are copied to one tree and IconProgramGenerator (Icon's copy of UniconProgramGenerator) writes the
# program (global declarations, the runtime, every file, method dispatchers, field accessors, jr_initProgram and main) to
# jprogram.icn. Icon checks neither argument counts nor that a method exists, so the generator does: a missing class, an
# unresolved member or a call with a wrong argument count is reported and fails the module.
# The compiler is Unicon 13.3's icont, Icon's translator and linker: it rejects Unicon's declarations and statements
# (class, package, import, ::, thread, critical, local initializers) but knows Unicon's built-in functions, keywords and
# message operators, so IconLanguageChecker first reports anything that is not Icon 9.5 (a call of a function Icon does
# not have, a keyword or a message operator) and fails the module.
# Then icont -u -c translates the program (a syntax error fails) and icont -u -o jrun.bat links it to an icode file (no
# executable: a small batch header and the icode, run by iconx.exe): an undeclared identifier (a procedure or a variable
# nothing declares; icont only warns and exits 0), an unresolved link reference or any other output fails the module.
# Then iconx runs it (Tier 3; Icon integration s1 check strength, Io/BBC BASIC/Wave newt1 precedent): the generator's
# output goes to a file (CR stripped) and its exit status is checked; it must print "Icon generator findings: 0",
# "Icon static initializers to run: N" and a random "Icon check key: <32 hex>" line (new for every generation). main
# (IconProgramGenerator -clinits) runs every static initializer; a Java exception one leaves is reported ("Icon static
# initializer X left exception E (reset)", every such line is printed here) and reset, and the run goes on. The run
# (stdin closed, timeout -k 10 ICON_RUN_TIMEOUT, default 1200 s) writes stdout to <object>/run.out and stderr to
# <object>/run.err (CR stripped). The module passes only when iconx exits 0 (an Icon run-time error, stop(), exit(n) with
# n != 0, a crash and a timeout give another status) and the last three non-empty lines of run.out are exactly
# "Icon program initialized", the key line and "Icon static initializers run: N (K left an exception)" with N = the
# generator's to-run count and K = the reset lines printed (exit(0) inside an initializer, a fake count or reset line
# fail). main also fails the run (exit 1) when the runtime set up left an exception or an Icon run-time error was turned
# into a failure (&error / &errornumber). No retries.
# This project's sources are written to <output>/src.
# Arguments: source_dir output_dir object_dir dependency_dir runtime_dir compiler "flags" artifactId fail_on_error

set -uo pipefail

export PATH="/usr/local/bin:/usr/bin:/bin:$PATH"
export LC_ALL=C

source_dir="$(cygpath -u "$1")"
output_dir="$(cygpath -u "$2")"
object_dir="$(cygpath -u "$3")"
dependency_dir="$(cygpath -u "$4")"
runtime_dir="$(cygpath -u "$5")"
compiler="$(cygpath -u "$6")"
read -r -a compiler_flags <<< "$7"
artifact="$8"
fail_on_error="${9:-true}"
generator="G:/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/src/main/java/org/allbinary/converter/icon/IconProgramGenerator.java"
checker="G:/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/src/main/java/org/allbinary/converter/icon/IconLanguageChecker.java"

if [ ! -d "$source_dir" ]; then
    echo "No Icon sources: $source_dir"
    exit 0
fi

rm -rf "$output_dir" "$object_dir"
tree="$object_dir/tree"
mkdir -p "$output_dir/src" "$output_dir/modules/$artifact" "$tree"
cp -R "$source_dir/." "$output_dir/src/"
# The sources again under modules/<artifactId>: all dependency jars are unpacked into one folder, so a class two modules
# have (a platform variant and its No*/Null*/None* stub) is only told apart there
cp -R "$source_dir/." "$output_dir/modules/$artifact/"
cp -R "$runtime_dir/." "$tree/"
if [ -d "$dependency_dir/src" ]; then
    cp -R "$dependency_dir/src/." "$tree/"
fi
# A file more dependency modules have: the one of a module that is not a No*/Null*/None* stub, else the one with more
# functions (a superset satisfies code written against the smaller one), as for Goose
if [ -d "$dependency_dir/modules" ]; then
    perl -e '
        use strict;
        my ($modules, $target) = @ARGV;
        my %candidates;
        opendir(my $dir, $modules) or exit 0;
        my @names = sort grep { !/^\./ && -d "$modules/$_" } readdir($dir);
        closedir($dir);
        for my $module (@names) {
            my @stack = ("");
            while (@stack) {
                my $relative = shift @stack;
                my $path = $relative eq "" ? "$modules/$module" : "$modules/$module/$relative";
                if (-d $path) {
                    opendir(my $sub, $path) or next;
                    push @stack, map { $relative eq "" ? $_ : "$relative/$_" } grep { !/^\./ } readdir($sub);
                    closedir($sub);
                } elsif ($relative =~ /.icn$/) {
                    push @{$candidates{$relative}}, $module;
                }
            }
        }
        sub stub { return $_[0] =~ /^(No|Null|None)[A-Z]/ ? 1 : 0; }
        sub members {
            my ($file) = @_;
            open(my $in, "<", $file) or return 0;
            my $count = 0;
            while (my $line = <$in>) { $count++ if $line =~ /^procedure /; }
            close($in);
            return $count;
        }
        for my $relative (sort keys %candidates) {
            my @list = @{$candidates{$relative}};
            next if @list < 2;
            my $best = $list[0];
            for my $module (@list[1..$#list]) {
                my ($a, $b) = (stub($best), stub($module));
                if ($a != $b) {
                    $best = $module if $a;
                } elsif (members("$modules/$module/$relative") > members("$modules/$best/$relative")) {
                    $best = $module;
                }
            }
            print "Icon duplicate file $relative: using $best (of @list)\n";
            system("cp", "$modules/$best/$relative", "$target/$relative");
        }
    ' "$dependency_dir/modules" "$tree"
fi
cp -R "$source_dir/." "$tree/"
echo "Icon files: $(find "$source_dir" -type f -name '*.icn' | wc -l)"

# A deep project folder plus a deep package can pass the Windows 260 character path limit, so the program is made in a
# short temporary copy of the tree
short_tree="$(mktemp -d /tmp/iconXXXXXX)"
trap 'rm -rf "$short_tree"' EXIT
cp -R "$tree/." "$short_tree/"
cd "$short_tree" || exit 1

fail() {
    echo "Icon static initializer run failed: $artifact ($1)"
    echo "Icon build failed: $artifact" >&2
    if [ "$fail_on_error" = "true" ]; then
        exit 1
    fi
    exit 0
}

# The generator: output to a file (CR stripped), its own exit status
java -Xmx2g "$generator" . jprogram.icn -clinits > "$object_dir/generator.raw" 2>&1
gen_status=$?
tr -d '\r' < "$object_dir/generator.raw" > "$object_dir/generator.out"
grep -v -E '^Icon (missing class|unresolved|arity):' "$object_dir/generator.out" | head -20
grep -E '^Icon (missing class|unresolved|arity):' "$object_dir/generator.out" | head -200
[ "$gen_status" = "0" ] || fail "generator exit $gen_status"
[ -f jprogram.icn ] || fail "no jprogram.icn"
# The classes the program has, so an optional dependency adder adds only classes no file defines
grep -h -o -E "^# j(class|interface) [A-Za-z0-9_\$]+" -r --include='*.icn' . | while IFS= read -r line; do echo "${line##* }"; done | sort -u > "$object_dir/defined.txt"
cp jprogram.icn "$object_dir/"

# A class no file of the program defines (an optional dependency of a dependency or a Java library class the runtime
# does not have), a member the program does not have or a call with a wrong argument count: the module fails so the
# dependency is added or the converter fixed
findings="$(grep -c -E '^Icon (missing class|unresolved|arity):' "$object_dir/generator.out")"
[ "$findings" = "0" ] || fail "generator findings $findings"
[ "$(grep -c -x 'Icon generator findings: 0' "$object_dir/generator.out")" = "1" ] || fail "no 'Icon generator findings: 0' line"
to_run_lines="$(grep -c -E '^Icon static initializers to run: [0-9]+$' "$object_dir/generator.out")"
key_lines="$(grep -c -E '^Icon check key: [0-9a-f]{32}$' "$object_dir/generator.out")"
[ "$to_run_lines" = "1" ] && [ "$key_lines" = "1" ] || fail "generator to-run/key lines $to_run_lines/$key_lines"
to_run_line="$(grep -E '^Icon static initializers to run: [0-9]+$' "$object_dir/generator.out")"
to_run="${to_run_line##* }"
key_line="$(grep -E '^Icon check key: [0-9a-f]{32}$' "$object_dir/generator.out")"

# Only Icon: a function, keyword or operator icont knows from Unicon fails the module
java "$checker" jprogram.icn > "$object_dir/checker.raw" 2>&1
checker_status=$?
tr -d '\r' < "$object_dir/checker.raw" > "$object_dir/checker.out"
grep -E '^Icon non-Icon ' "$object_dir/checker.out" | head -100
language_findings="$(grep -c -E '^Icon non-Icon ' "$object_dir/checker.out")"
[ "$checker_status" = "0" ] || { head -20 "$object_dir/checker.out"; fail "language checker exit $checker_status"; }
[ "$language_findings" = "0" ] || fail "Icon language findings $language_findings"

# -u at -c too: it marks the undeclared identifiers that the link reports (without it the link is silent)
"$compiler" "${compiler_flags[@]}" -u -c jprogram.icn > "$object_dir/compile.raw" 2>&1
compile_status=$?
tr -d '\r' < "$object_dir/compile.raw" > "$object_dir/compile.out"
if [ "$compile_status" != "0" ] || [ -n "$(tr -d '[:space:]' < "$object_dir/compile.out")" ]; then
    head -100 "$object_dir/compile.out"
    fail "icont -c exit $compile_status"
fi
# -o jrun.bat: an icode file with a batch header (no executable); any output (an undeclared identifier warning, an
# unresolved reference, an inconsistent redeclaration) is an error
"$compiler" "${compiler_flags[@]}" -u -o jrun.bat jprogram.u > "$object_dir/link.raw" 2>&1
link_status=$?
tr -d '\r' < "$object_dir/link.raw" > "$object_dir/link.out"
if [ "$link_status" != "0" ] || [ -n "$(tr -d '[:space:]' < "$object_dir/link.out")" ]; then
    head -200 "$object_dir/link.out"
    fail "icont link exit $link_status"
fi
[ -f jrun.bat ] || fail "no jrun.bat"

# The run (stdin closed): every static initializer (Tier 3); iconx keeps the exit code of the program
timeout -k 10 "${ICON_RUN_TIMEOUT:-1200}" "$(dirname "$compiler")/iconx.exe" jrun.bat < /dev/null > "$object_dir/run.raw" 2> "$object_dir/run.errraw"
run_status=$?
tr -d '\r' < "$object_dir/run.raw" > "$object_dir/run.out"
tr -d '\r' < "$object_dir/run.errraw" > "$object_dir/run.err"
grep -a -v -E '^Icon static initializer [A-Za-z0-9_$]+__clinit left exception .* \(reset\)$' "$object_dir/run.out" | head -60
grep -a -E '^Icon static initializer [A-Za-z0-9_$]+__clinit left exception .* \(reset\)$' "$object_dir/run.out"
head -60 "$object_dir/run.err"
[ "$run_status" = "0" ] || fail "iconx run exit $run_status"
resets="$(grep -a -c -E '^Icon static initializer [A-Za-z0-9_$]+__clinit left exception .* \(reset\)$' "$object_dir/run.out")"
expected_count="Icon static initializers run: $to_run ($resets left an exception)"
last_three=()
while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || continue
    last_three+=("$line")
    [ "${#last_three[@]}" -gt 3 ] && last_three=("${last_three[@]:1}")
done < "$object_dir/run.out"
[ "${#last_three[@]}" = "3" ] || fail "fewer than 3 run lines"
[ "${last_three[0]}" = "Icon program initialized" ] || fail "third last run line is not 'Icon program initialized': ${last_three[0]}"
[ "${last_three[1]}" = "$key_line" ] || fail "second last run line is not the key line: ${last_three[1]}"
[ "${last_three[2]}" = "$expected_count" ] || fail "last run line is not '$expected_count': ${last_three[2]}"
echo "$expected_count"
echo "Icon run checked: $artifact ($to_run static initializers, $resets left an exception)"
echo "Icon checked: $artifact ($(grep -c '^procedure ' jprogram.icn) procedures)"
exit 0
