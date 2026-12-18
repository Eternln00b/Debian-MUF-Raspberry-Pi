#!/bin/bash

# A .conf file describes an image ( main.sh -f my_build.conf ).
# It's read line by line, it's never executed ( no "source" ) : a .conf file found on internet can't run commands as root.
# Only the known variables are accepted, their values are checked here, the model and the architecture by rpi_validation.py.

conf_reading() {

	local conf_file=$1
	local line_num=0
	local conf_line=""
	local conf_key=""
	local conf_value=""

	if [[ ! -f "${conf_file}" || ! -r "${conf_file}" ]];then

		msg_err "The file ${conf_file} doesn't exist or can't be read..."
		return 1

	fi

	while IFS= read -r conf_line || [[ -n "${conf_line}" ]]
	do

		line_num=$((line_num + 1))

		# the spaces around the line and the Windows end of line ( \r ) are removed
		conf_line="${conf_line%$'\r'}"
		conf_line="$(echo "${conf_line}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"

		# the empty lines and the comments are skipped
		[[ -z "${conf_line}" || "${conf_line}" == \#* ]] && continue

		# the spaces around "=" are accepted ( rpi_model = RPi4 )
		if [[ ! "${conf_line}" =~ ^([a-z_]+)[[:space:]]*=[[:space:]]*(.*)$ ]];then

			msg_err "${conf_file}, line ${line_num} : '${conf_line}' isn't a 'variable=value' line"
			return 1

		fi

		conf_key="${BASH_REMATCH[1]}"
		conf_value="${BASH_REMATCH[2]}"

		# the quotes around the value are removed ( 'value' or "value" )
		if [[ "${conf_value}" =~ ^\'(.*)\'$ || "${conf_value}" =~ ^\"(.*)\"$ ]];then

			conf_value="${BASH_REMATCH[1]}"

		fi

		case "${conf_key}" in

			rpi_model)

				# the model is checked by rpi_validation.py, only the characters are checked here
				if [[ ! "${conf_value}" =~ ^[A-Za-z0-9+_-]+$ ]];then

					msg_err "${conf_file}, line ${line_num} : '${conf_value}' isn't a valid model name"
					return 1

				fi
				conf_model="${conf_value}"
				;;

			arch)

				# empty : the default architecture of the model
				if [[ -n "${conf_value}" && ! "${conf_value}" =~ ^[a-z0-9_]+$ ]];then

					msg_err "${conf_file}, line ${line_num} : '${conf_value}' isn't a valid architecture name"
					return 1

				fi
				conf_arch="${conf_value}"
				;;

			img_light|img_compress|apt_update)

				if [[ "${conf_value}" != "true" && "${conf_value}" != "false" ]];then

					msg_err "${conf_file}, line ${line_num} : ${conf_key} must be true or false ( not '${conf_value}' )"
					return 1

				fi

				case "${conf_key}" in

					img_light) conf_light="${conf_value}" ;;
					img_compress) conf_comp="${conf_value}" ;;
					apt_update) conf_update="${conf_value}" ;;

				esac
				;;

			*)

				msg_warn "${conf_file}, line ${line_num} : the variable '${conf_key}' is unknown, it's ignored"
				;;

		esac

	done < "${conf_file}"

	# the model is the only required value ( later, the menu will ask what is missing )
	if [[ -z "${conf_model}" ]];then

		msg_err "${conf_file} doesn't give the model of the Raspberry Pi ( rpi_model=... )"
		return 1

	fi

}
