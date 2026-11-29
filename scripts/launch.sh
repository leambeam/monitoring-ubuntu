#!/usr/bin/env bash
#
# Run two mp-launch jobs concurrently in the background.
# Send four blank responses to accept mp-launch's defaults, then "3"
# to select target.yaml as the cloud-init configuration.

# ./render.py

(
	mp-launch target-1 <<<$'\n\n\n\n3' &>/dev/null
	status=$?
	echo -e "target-1 finished (exit - $status)\n"
) &

(
	mp-launch target-2 <<<$'\n\n\n\n3' &>/dev/null
	status=$?
	echo -e "target-2 finished (exit - $status)\n"
) &

wait
