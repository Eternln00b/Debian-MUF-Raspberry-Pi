#!/bin/bash

# The state of each step is shown with a smiley :
# [ :) ] done / [ :| ] in progress / [ :/ ] warning / [ :( ] error
#
# build_log : the file where the details of the build are written ( empty : no log file )
# verbose   : true = the details are also shown on the screen ( switch -v )

msg_print() {

	local smiley=$1
	local color_code=$2
	local msg_text=$3
	local msg_fd=$4
	local color_on=""
	local color_off=""

	# the colors are only used in a terminal, not when the output goes to a file
	if [[ -t ${msg_fd} ]];then

		color_on="\e[${color_code}m"
		color_off="\e[0m"

	fi

	echo -en "${color_on}[ ${smiley} ]${color_off} ${msg_text}\n" >&${msg_fd}

	if [[ -n "${build_log}" && -w "${build_log}" ]];then

		echo -en "$(date '+%H:%M:%S') [ ${smiley} ] ${msg_text}\n" >> "${build_log}"

	fi

}

msg_ok() {

	msg_print ":)" "1;32" "$1" 1

}

msg_run() {

	msg_print ":|" "1;36" "$1" 1

}

msg_warn() {

	msg_print ":/" "1;33" "$1" 1

}

msg_err() {

	msg_print ":(" "1;31" "$1" 2

	# where to find the details, when they aren't on the screen
	if [[ -n "${build_log}" && "${verbose}" != true ]];then

		echo -en "       The details are in ${build_log}\n" >&2

	fi

}

run_cmd() {

	# the command runs as it is : its output goes in the log file, or on the screen with -v
	if [[ "${verbose}" = true || -z "${build_log}" ]];then

		"$@"

	else

		echo -en "\n$(date '+%H:%M:%S') \$ $*\n" >> "${build_log}"
		"$@" >> "${build_log}" 2>&1

	fi

}
