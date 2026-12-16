#!/bin/sh
# The packages that a job of CI needs, from Ubuntu's archive: what the
# install step of every workflow runs (.github/workflows).
# usage: tools/ci-install.sh <package>...
# env:   TRIES=3 (how many times the lists are read and the install is tried)
#        PAUSE=20 (seconds between two tries)
#
# A runner now and then starts without Ubuntu's package sources (issue
# #487): `apt-get update` reads Microsoft's and nothing else there, and
# `apt-get install` then stops at "Unable to locate package" for every
# name. So an install that fails is tried again, with the lists read anew.
# When the last try fails as well, the step says why in a line that GitHub
# shows on the run's page: which packages apt has no source for, and that
# the job wants running again, on a runner that has the sources. Nobody
# has to read the log to find that out. The sources that the runner did
# read follow in the log.
TRIES=${TRIES:-3}
PAUSE=${PAUSE:-20}

if [ $# -eq 0 ]; then
    echo "usage: tools/ci-install.sh <package>..." >&2
    exit 2
fi

try=1
while :; do
    sudo apt-get update
    if sudo apt-get install -y --no-install-recommends "$@"; then
        exit 0
    fi
    # The names that apt has no package for: none, when the install failed
    # for another reason.
    unknown=
    for package in "$@"; do
        if ! apt-cache show "$package" > /dev/null 2>&1; then
            unknown="$unknown $package"
        fi
    done
    if [ "$try" -ge "$TRIES" ]; then
        break
    fi
    echo "::warning title=The install failed::Try $try of $TRIES${unknown:+: apt has no package named$unknown}. The lists are read again in $PAUSE seconds."
    try=$((try + 1))
    sleep "$PAUSE"
done

if [ -n "$unknown" ]; then
    echo "::error title=The runner has no source for these packages::apt has no package named$unknown, after $TRIES tries. A runner that starts without Ubuntu's package sources does this (issue #487): run the job again."
else
    echo "::error title=The install failed::apt-get install failed $TRIES times, and apt knows every package by name: the reason is in the log above."
fi
echo "The package sources that this runner read:"
apt-cache policy
exit 1
