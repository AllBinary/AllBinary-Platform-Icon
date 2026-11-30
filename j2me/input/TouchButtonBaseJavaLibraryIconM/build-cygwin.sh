#!/usr/bin/env bash

# Checks the Icon files the Icon converter generated. The Icon files are the Unicon converter's output (the Goose
# converter's output translated to Icon procedures by GooseToUniconTranslator), so a project is one program like Unicon:
# the hand written runtime, the Icon sources of the dependencies (META-INF/icon/src of their jars) and this project are
# copied to one tree and UniconProgramGenerator writes the program (global declarations, the runtime, every file, method
# dispatchers, field accessors, jr_initProgram and main) to jprogram.icn. Icon checks neither argument counts nor that a
# method exists, so the generator does: a missing class, an unresolved member or a call with a wrong argument count is
# reported and fails the module.
# The compiler is Unicon 13.3's icont, Icon's translator and linker: it rejects Unicon's declarations and statements
# (class, package, import, ::, thread, critical, local initializers) but knows Unicon's built-in functions, keywords and
# message operators, so IconLanguageChecker first reports anything that is not Icon 9.5 (a call of a function Icon does
# not have, a keyword or a message operator) and fails the module.
# Then icont -u -c translates the program (a syntax error fails) and icont -u -o NUL links it without writing an
# executable: an undeclared identifier (a procedure or a variable nothing declares; icont only warns and exits 0), an
# unresolved link reference or any other output fails the module. Nothing runs.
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
generator="G:/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/src/main/java/org/allbinary/converter/unicon/UniconProgramGenerator.java"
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
generated="$(java "$generator" . jprogram.icn)" || { echo "$generated"; exit 1; }
echo "$generated" | grep -v -E '^Unicon (missing class|unresolved|arity):' | head -20
echo "$generated" | grep -E '^Unicon (missing class|unresolved|arity):' | head -200
# The classes the program has, so an optional dependency adder adds only classes no file defines
grep -h -o -E "^# j(class|interface) [A-Za-z0-9_\$]+" -r --include='*.icn' . | sed 's/^.* //' | sort -u > "$object_dir/defined.txt"
cp jprogram.icn "$object_dir/"

# Only Icon: a function, keyword or operator icont knows from Unicon fails the module
language="$(java "$checker" jprogram.icn)" || { echo "$language"; exit 1; }
echo "$language" | grep -E '^Icon non-Icon ' | head -100
language_findings="$(echo "$language" | grep -c -E '^Icon non-Icon ')"

errors=0
compile_status=0
link_status="not run"
# -u at -c too: it marks the undeclared identifiers that the link reports (without it the link is silent)
compile_output="$("$compiler" "${compiler_flags[@]}" -u -c jprogram.icn 2>&1)"
compile_status=$?
if [ "$compile_status" != "0" ] || [ -n "$(echo "$compile_output" | tr -d '[:space:]')" ]; then
    echo "$compile_output" | head -100
    errors=$((errors + 1 + $(echo "$compile_output" | grep -c -E ' # |error')))
else
    # -o NUL: the link writes no executable; any output (an undeclared identifier warning, an unresolved reference, an
    # inconsistent redeclaration) is an error
    link_output="$("$compiler" "${compiler_flags[@]}" -u -o NUL jprogram.u 2>&1)"
    link_status=$?
    if [ "$link_status" != "0" ] || [ -n "$(echo "$link_output" | tr -d '[:space:]')" ]; then
        echo "$link_output" | head -200
        errors=$((errors + 1 + $(echo "$link_output" | grep -c -E 'undeclared identifier|cannot resolve reference|redeclaration')))
    fi
fi
# A class no file of the program defines (an optional dependency of a dependency or a Java library class the runtime
# does not have), a member the program does not have or a call with a wrong argument count: the module fails so the
# dependency is added or the converter fixed
findings="$(echo "$generated" | grep -c -E '^Unicon (missing class|unresolved|arity):')"
errors=$((errors + findings + language_findings))
if [ "$errors" = "0" ]; then
    echo "Icon checked: $artifact ($(grep -c '^procedure ' jprogram.icn) procedures)"
    exit 0
fi
echo "Icon errors: $errors (generator findings $findings, Icon language findings $language_findings, icont -c exit $compile_status, link exit $link_status)"
echo "Icon build failed: $artifact" >&2
if [ "$fail_on_error" = "true" ]; then
    exit 1
fi
exit 0
