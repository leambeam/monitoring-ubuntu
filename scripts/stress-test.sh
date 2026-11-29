#!/usr/bin/env bash
#
# Load CPU, memory, disk, and stop node_exporter to trigger Prometheus alerts.
# Memory and disk fill amounts use each host's current capacity and usage.
# Resource percentages are approximate and results can differ, so adjust calibration (in cpu and memory) accordingly.

set -euo pipefail

cpu_percent=85
memory_percent=85
disk_percent=85
duration_minutes=15
requires_stress_ng=false
disk_filled=false
stress_args=(--metrics --verify --temp-path /tmp)
fill_file="$HOME/fill-disk-${RANDOM}.img"

usage() {
	cat <<-USAGE
		Usage: $0 [OPTIONS]
		  --cpu [PCT]       Load CPU (default: 85%)
		  --memory [PCT]    Load memory (vRAM) (default: 85%)
		  --disk [PCT]      Load disk (default: 85%)
		  --node-down       Stop the node_exporter service to trigger NodeExporterTargetDown. Can't be combined with other tests.
		  --duration [MIN]  Run time (default: 15 minutes)
		  -h, --help        Show this help

		Examples:
		  $0 --cpu --memory --disk                           Use the defaults
		  $0 --cpu                                           CPU only, using the defaults
		  $0 --cpu 90 --memory 90 --disk 90 --duration 20    Use custom values
	USAGE
}

cpu() {
	# When CPU test runs by itself, the usage can be 3 percentage points below --cpu-load
	# However, when it is coupled with disk and memory tests it is always at 100%
	local cpu_load calibration_percent=3

	cpu_load=$((cpu_percent + calibration_percent))
	# --cpu-load above 100 is invalid for stress-ng, so cap the calibrated value
	if ((cpu_load > 100)); then
		cpu_load=100
	fi

	requires_stress_ng=true
	stress_args+=(
		--cpu 0
		--cpu-load "$cpu_load"
		--cpu-method bitops
	)
}

memory() {
	local total_bytes used_bytes target_used_bytes fill_bytes calibration_bytes

	# On the test VM, memory usage can land about 17 MiB below target
	calibration_bytes=$((17 * 1024 * 1024))
	read -r total_bytes used_bytes < <(free -b | awk 'NR==2 {print $2,$3}')
	# +99 turns bash's truncating integer division into round-up
	target_used_bytes=$(((total_bytes * memory_percent + 99) / 100))

	if ((used_bytes >= target_used_bytes)); then
		echo "Memory usage is already at or above ${memory_percent}% — skipping memory workload" >&2
		return 0
	fi

	fill_bytes=$((target_used_bytes - used_bytes + calibration_bytes))

	requires_stress_ng=true
	stress_args+=(
		--vm 1
		--vm-bytes "${fill_bytes}b"
		--vm-keep
		--vm-method write64
		--vm-madvise normal
	)
}

disk() {
	local used_bytes avail_bytes total_bytes target_used_bytes fill_bytes root_dev home_dev

	# Check if the fill file is on the measured partition
	root_dev=$(df --output=source / | tail -n1)
	home_dev=$(df --output=source "$HOME" | tail -n1)
	if [[ $root_dev != "$home_dev" ]]; then
		echo "$HOME is on a different partition than / — skipping disk workload" >&2
		return 0
	fi

	read -r used_bytes avail_bytes < <(df -B1 --output=used,avail / | tail -n1)
	# Use df's Use% denominator (used + available), not the full Size.
	total_bytes=$((used_bytes + avail_bytes))
	# How many bytes would equal to ~85%
	target_used_bytes=$(((total_bytes * disk_percent + 99) / 100))
	fill_bytes=$((target_used_bytes - used_bytes))

	if ((fill_bytes <= 0)); then
		echo "Disk is already at or above ${disk_percent}% — skipping disk workload" >&2
		return 0
	fi

	trap 'rm -f "$fill_file"' EXIT
	dd if=/dev/zero of="$fill_file" bs=4M count="$fill_bytes" iflag=count_bytes
	disk_filled=true
}

node_down() {
	# always start the service back
	trap 'sudo systemctl start node_exporter' EXIT
	sudo systemctl stop node_exporter
	echo "node_exporter down. Holding for ${duration_minutes}m" >&2
	sleep "${duration_minutes}m"
}

main() {
	local option value
	local want_cpu=false want_memory=false want_disk=false want_node_down=false

	if (($# == 0)); then
		usage >&2
		exit 1
	fi

	while (($#)); do
		case "$1" in
		--cpu | --memory | --disk | --duration)
			option=$1
			shift

			value=''
			if [[ ${1-} =~ ^[0-9]+$ ]]; then
				value=$1
				shift
			fi

			case "$option" in
			--cpu)
				cpu_percent=${value:-$cpu_percent}
				want_cpu=true
				;;
			--memory)
				memory_percent=${value:-$memory_percent}
				want_memory=true
				;;
			--disk)
				disk_percent=${value:-$disk_percent}
				want_disk=true
				;;
			--duration)
				duration_minutes=${value:-$duration_minutes}
				;;
			esac
			;;

		--node-down)
			want_node_down=true
			shift
			;;

		--help | -h)
			usage
			exit 0
			;;
		*)
			usage >&2
			exit 1
			;;
		esac
	done

	# can't combine node_down with other tests, node_exporter will be down,
	# Prometheus won't scrape fresh metrics and trigger alerts
	if $want_node_down; then
		if $want_cpu || $want_memory || $want_disk; then
			echo -e "Can't combine --node-down with other tests\n" >&2
			usage >&2
			exit 1
		fi
		node_down
		exit 0
	fi

	# can't run with stray --duration
	if ! ($want_cpu || $want_memory || $want_disk || $want_node_down); then
		usage >&2
		exit 1
	fi

	if $want_cpu; then cpu; fi
	if $want_memory; then memory; fi
	if $want_disk; then disk; fi

	if $requires_stress_ng; then
		stress_args+=(--timeout "${duration_minutes}m")
		stress-ng "${stress_args[@]}"
	elif $disk_filled; then
		# Disk-only run: keep the fill file in place so Prometheus alert has time to fire
		echo "Holding disk usage at ~${disk_percent}% for ${duration_minutes}m" >&2
		sleep "${duration_minutes}m"
	fi
}

main "$@"
