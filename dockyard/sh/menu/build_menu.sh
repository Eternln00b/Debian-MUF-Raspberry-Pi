#!/bin/bash

# The menu ( whiptail ) asks what is missing to build an image : with "sudo ./main.sh" alone, or with an incomplete .conf file.
# It fills the same variables as the switches and the .conf file ( rpi_model, arch, img_light, img_comp, apt_update, Kernel_cfg ) :
# one build engine, several ways to start it. The model and the architecture are still checked by rpi_validation.py.
# The settings of the image ( usr_settings ) are shown already filled, they are written only if the user changes them.

menu_wt() {

	# whiptail writes the choice on stderr : it's swapped with stdout to be read with $( )
	local menu_title="Debian MUF Raspberry Pi"
	whiptail --backtitle "${menu_title}" "$@" 3>&1 1>&2 2>&3

}

menu_chck() {

	if [[ ! -x $(command -v whiptail) ]];then

		msg_err "whiptail isn't installed... please update your packages."
		return 1

	elif [[ ! -t 0 || ! -t 1 ]];then

		msg_err "The menu needs a terminal : describe the image with the switches or a .conf file"
		return 1

	fi

}

menu_usr_value() {

	# the value of a variable of usr_settings, read as text ( the file isn't executed )
	local usr_file=$1
	local usr_key=$2
	local usr_value=""
	local sq="'"
	local sq_esc="'\\''"

	usr_value=$(grep -E "^${usr_key}=" "${usr_file}" 2>/dev/null | tail -n 1)
	usr_value="${usr_value#${usr_key}=}"

	if [[ "${usr_value}" =~ ^\'(.*)\'$ || "${usr_value}" =~ ^\"(.*)\"$ ]];then

		usr_value="${BASH_REMATCH[1]}"

	fi

	# a quote written by menu_usr_write ( '\'' ) is turned back into a simple quote
	echo "${usr_value//"${sq_esc}"/${sq}}"

}

menu_usr_write() {

	# a variable of usr_settings is replaced, the other lines and the comments are kept
	# the value is written between simple quotes, a simple quote inside becomes '\'' ( the file is read by bash in the chroot )
	local usr_file=$1
	local usr_key=$2
	local sq="'"
	local sq_esc="'\\''"
	local usr_value="${3//"${sq}"/${sq_esc}}"
	local usr_tmp="${usr_file}.menu"
	local usr_line=""
	local key_found=false

	/bin/cat /dev/null > "${usr_tmp}"

	while IFS= read -r usr_line || [[ -n "${usr_line}" ]]
	do

		if [[ "${usr_line}" == "${usr_key}="* ]];then

			echo "${usr_key}='${usr_value}'" >> "${usr_tmp}"
			key_found=true

		else

			echo "${usr_line}" >> "${usr_tmp}"

		fi

	done < "${usr_file}"

	[[ ${key_found} = false ]] && echo "${usr_key}='${usr_value}'" >> "${usr_tmp}"

	# cat instead of mv : the file keeps its owner ( the user, not root )
	/bin/cat "${usr_tmp}" > "${usr_file}"
	rm -f "${usr_tmp}"

}

menu_conf_write() {

	# the choices of the menu, written as a .conf file ( read by build_conf.sh with -f )
	local conf_path=$1

	mkdir -p "$(dirname "${conf_path}")"
	/bin/cat /dev/null > "${conf_path}"
	/bin/cat <<menu_conf >> "${conf_path}"
# written by the menu on $(date '+%Y-%m-%d %H:%M') : sudo ./main.sh -f ${conf_path##*/}

rpi_model='${rpi_model}'
arch='${arch}'
img_light=${img_light}
img_compress=${img_comp}
apt_update=${apt_update}
menu_conf

	chown $(id -u ${called_by}):$(id -g ${called_by}) "$(dirname "${conf_path}")" "${conf_path}" 2>/dev/null

}

menu_input() {

	# an input box checked by a regex : asked again until the value is valid, empty = cancel ( return 1 )
	local input_txt=$1
	local input_value=$2
	local input_regex=$3
	local input_err=$4
	local input_new=""
	local input_chck=1

	# asked again while the value doesn't match the regex
	while [[ ${input_chck} -ne 0 ]]
	do

		input_new=$(menu_wt --title "Settings of the image" --inputbox "${input_txt}" ${menu_h} ${menu_w} "${input_value}") || return 1
		input_chck=$([[ "${input_new}" =~ ${input_regex} ]]; echo $?)

		if [[ ${input_chck} -ne 0 ]];then

			menu_wt --title "Settings of the image" --msgbox "'${input_new}' : ${input_err}" 10 ${menu_w}
			input_value="${input_new}"

		fi

	done

	echo "${input_new}"

}

build_menu() {

	local usr_file="${ITEMS}/distro/usr_settings"
	local usr_default="${ITEMS}/distro/usr_settings.default"
	local usr_src="${usr_file}"
	local models_lst=""
	local model_items=()
	local model_line=""
	local m_name=""
	local m_default=""
	local m_archs=""
	local arch_items=()
	local arch_state=""
	local opts=""
	local opt_items=()
	local new_user=""
	local new_pass=""
	local new_pass_chck=""
	local new_host=""
	local new_tz=""
	local new_lcode=""
	local new_lang=""
	local new_keyb=""
	local usr_changed=false
	local summary=""
	local opts_txt=""
	local pass_ok=false
	local tz_ok=false
	local conf_path=""

	# return 2 : the menu can't open ( the message is already shown ), return 1 : the user closed it
	menu_chck || return 2

	# the models and their architectures come from rpi_validation.py : the same list as the checks of the build
	models_lst=$(python3 -I "${WORKS}/py/rpi_validation.py" --list --models "${csv_fd}/rpi_models.csv" --buildcfg "${csv_fd}/construction_cfg.csv")

	if [[ $? -ne 0 || -z "${models_lst}" ]];then

		msg_err "${models_lst:-The list of the models is not readable...}"
		return 2

	fi

	# 1. the model ( the one of the .conf file is selected if there's one )
	while IFS='|' read -r m_name m_default m_archs
	do

		# the description : the only architecture, or the default one and the others
		if [[ $(echo ${m_archs} | wc -w) -eq 1 ]];then
		
			model_items+=("${m_name}" "${m_archs}")
		
		else
		
			model_items+=("${m_name}" "${m_default:-to choose} ( also : $(echo " ${m_archs} " | sed "s| ${m_default} | |" | xargs) )")
		
		fi

	done <<< "${models_lst}"

	rpi_model=$(menu_wt --title "Raspberry Pi" --default-item "${rpi_model:-RPi4}" \
		--menu "Choose the model of the Raspberry Pi :" ${menu_h} ${menu_w} 12 "${model_items[@]}") || return 1

	model_line=$(grep "^${rpi_model}|" <<< "${models_lst}")
	IFS='|' read -r m_name m_default m_archs <<< "${model_line}"

	# 2. the architecture, only asked if the model has several ones ( the default one is selected )
	if [[ $(echo ${m_archs} | wc -w) -eq 1 ]];then

		arch="${m_archs}"

	else

		[[ " ${m_archs} " != *" ${arch} "* ]] && arch="${m_default:-${m_archs%% *}}"

		for a in ${m_archs}
		do

			arch_state="OFF"
			[[ "${a}" == "${arch}" ]] && arch_state="ON"
			arch_items+=("${a}" "$( [[ "${a}" == "aarch64" ]] && echo "64-bit" || echo "32-bit" )$( [[ "${a}" == "${m_default}" ]] && echo " ( default )" )" "${arch_state}")

		done

		arch=$(menu_wt --title "Architecture" --radiolist "Choose the architecture of the ${rpi_model} :" \
			11 ${menu_w} 3 "${arch_items[@]}") || return 1

	fi

	# 3. the options ( the switches -l, -x, -u, -k and the .conf file select them already )
	opt_items=("light" "lighter image : no doc, no manuals ( -l )" "$( [[ ${img_light} = true ]] && echo ON || echo OFF )"
		"compress" "compressed image, xz ( -x )" "$( [[ ${img_comp} = true ]] && echo ON || echo OFF )"
		"update" "update this computer first ( -u )" "$( [[ ${apt_update} = true ]] && echo ON || echo OFF )"
		"kernel" "configure the kernel, menuconfig ( -k )" "$( [[ ${Kernel_cfg} = true ]] && echo ON || echo OFF )")

	opts=$(menu_wt --title "Options" --separate-output --checklist "Choose the options ( space to select ) :" \
		12 ${menu_w} 4 "${opt_items[@]}") || return 1

	img_light=false; img_comp=false; apt_update=false; Kernel_cfg=false
	[[ "${opts}" == *light* ]] && img_light=true
	[[ "${opts}" == *compress* ]] && img_comp=true
	[[ "${opts}" == *update* ]] && apt_update=true
	[[ "${opts}" == *kernel* ]] && Kernel_cfg=true

	# 4. the settings of the image : the current ones ( usr_settings, or the default ones the first time ) are shown
	[[ ! -f "${usr_file}" ]] && usr_src="${usr_default}"
	new_user=$(menu_usr_value "${usr_src}" user)
	new_host=$(menu_usr_value "${usr_src}" hostname)
	new_tz=$(menu_usr_value "${usr_src}" timezone)
	new_lcode=$(menu_usr_value "${usr_src}" LANG_CODE)
	new_lang=$(menu_usr_value "${usr_src}" LANG)
	new_keyb=$(menu_usr_value "${usr_src}" keyb_layout)

	if ! menu_wt --title "Settings of the image" --yes-button "Keep" --no-button "Change" --yesno \
		"The image will use these settings :\n\n  user      : ${new_user}\n  hostname  : ${new_host}\n  timezone  : ${new_tz}\n  locale    : ${new_lcode}\n  language  : ${new_lang}\n  keyboard  : ${new_keyb}\n\nKeep them or change them ?" 17 ${menu_w};then

		new_user=$(menu_input "Default user ( changed at the first login ) :" "${new_user}" '^[a-z_][a-z0-9_-]{0,31}$' \
			"lowercase letters, digits, - and _ only") || return 1

		# the password is asked twice, empty = the current one is kept
		pass_ok=false

		while [[ ${pass_ok} = false ]]
		do

			new_pass=$(menu_wt --title "Settings of the image" --passwordbox "Default password ( empty : the current one is kept ) :" 10 ${menu_w}) || return 1

			if [[ -z "${new_pass}" ]];then

				pass_ok=true

			else

				new_pass_chck=$(menu_wt --title "Settings of the image" --passwordbox "Confirm the password :" 10 ${menu_w}) || return 1

				if [[ "${new_pass}" == "${new_pass_chck}" ]];then

					pass_ok=true

				else

					menu_wt --title "Settings of the image" --msgbox "The passwords don't match." 10 ${menu_w}

				fi

			fi

		done

		new_host=$(menu_input "Hostname :" "${new_host}" '^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$' \
			"letters, digits and - only ( not at the start or at the end )") || return 1

		# the timezone is checked with the list of this computer when it has one
		tz_ok=false

		while [[ ${tz_ok} = false ]]
		do

			new_tz=$(menu_input "Timezone ( Europe/Brussels, Etc/Universal... ) :" "${new_tz}" '^[A-Za-z0-9_+/-]+$' \
				"not a timezone name") || return 1

			if [[ ! -d /usr/share/zoneinfo || -f "/usr/share/zoneinfo/${new_tz}" ]];then

				tz_ok=true

			else

				menu_wt --title "Settings of the image" --msgbox "'${new_tz}' isn't a known timezone ( see 'timedatectl list-timezones' )." 10 ${menu_w}

			fi

		done

		new_lcode=$(menu_input "Locale ( en_US, fr_BE, de_DE... ) :" "${new_lcode}" '^[a-z]{2,3}_[A-Z]{2}$' \
			"the format is language_COUNTRY ( fr_BE )") || return 1
		new_lang=$(menu_input "Language of the messages ( en, fr, fr_BE... ) :" "${new_lang}" '^[a-z]{2,3}(_[A-Z]{2})?$' \
			"the format is language or language_COUNTRY ( fr or fr_BE )") || return 1
		new_keyb=$(menu_input "Keyboard layout ( us, fr, be, de... ) :" "${new_keyb}" '^[a-z]{2,3}(,[a-z]{2,3})*$' \
			"a layout is 2 or 3 lowercase letters ( be, us, fr... )") || return 1
		usr_changed=true

	fi

	# 5. the summary : nothing is written before the user agrees
	# the options chosen, on one line ( none if no option )
	[[ ${img_light} = true ]] && opts_txt="${opts_txt}, light image"
	[[ ${img_comp} = true ]] && opts_txt="${opts_txt}, compressed"
	[[ ${apt_update} = true ]] && opts_txt="${opts_txt}, update first"
	[[ ${Kernel_cfg} = true ]] && opts_txt="${opts_txt}, kernel config"
	opts_txt="${opts_txt#, }"

	summary="The image :\n\n  model        : ${rpi_model}\n  architecture : ${arch}\n  options      : ${opts_txt:-none}\n\n"
	summary="${summary}The settings of the image :\n\n  user         : ${new_user}\n  hostname     : ${new_host}\n  timezone     : ${new_tz}\n  locale       : ${new_lcode}\n  language     : ${new_lang}\n  keyboard     : ${new_keyb}"

	menu_wt --title "Summary" --yes-button "Build" --no-button "Cancel" --yesno "${summary}\n\nBuild this image ?" 22 ${menu_w} || return 1

	if [[ ${usr_changed} = true ]];then

		# the first time, usr_settings is created from the default settings ( usr_settings.default isn't edited )
		if [[ ! -f "${usr_file}" ]];then

			cp "${usr_default}" "${usr_file}"
			chown $(id -u ${called_by}):$(id -g ${called_by}) "${usr_file}"

		fi

		menu_usr_write "${usr_file}" user "${new_user}"
		[[ -n "${new_pass}" ]] && menu_usr_write "${usr_file}" password "${new_pass}"
		menu_usr_write "${usr_file}" hostname "${new_host}"
		menu_usr_write "${usr_file}" timezone "${new_tz}"
		menu_usr_write "${usr_file}" LANG_CODE "${new_lcode}"
		menu_usr_write "${usr_file}" LANG "${new_lang}"
		menu_usr_write "${usr_file}" keyb_layout "${new_keyb}"

	fi

	# 6. the choices can be saved as a .conf file, to build the same image again without the menu
	if menu_wt --title "Save" --yes-button "Save" --no-button "No" --yesno "Save these choices in a .conf file ?\n( sudo ./main.sh -f <file> builds the same image without the menu )" 10 ${menu_w};then

		# a relative path is in the folder of the project ( the full path doesn't fit in the box )
		conf_path=$(menu_wt --title "Save" --inputbox "Path of the .conf file ( relative to the folder of the project ) :" 10 ${menu_w} "confs/${rpi_model//+/_Plus}-${arch}.conf")
		[[ -n "${conf_path}" && "${conf_path}" != /* ]] && conf_path="${BUILD_AREA}/${conf_path}"

		[[ -n "${conf_path}" ]] && menu_conf_write "${conf_path}"

	fi

	# the menu is closed : the screen is cleaned first, otherwise clear would erase the messages
	clear
	[[ ${usr_changed} = true ]] && msg_ok "The settings of the image are saved in ${usr_file}"
	[[ -n "${conf_path}" ]] && msg_ok "The choices of the menu are saved in ${conf_path}"
	return 0

}
