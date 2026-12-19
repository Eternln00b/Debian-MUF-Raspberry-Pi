#!/usr/bin/env python3

# Author : https://github.com/Eternln00b

# The Raspberry Pi model and the architecture are checked before anything is downloaded.
#
#   known model   + architecture of the model     -> the build goes on, no message
#   known model   + other architecture            -> error, the build stops
#   unknown model + supported architecture        -> warning, the build goes on ( nothing is guaranteed )
#   any model     + recognized but not supported  -> error, the build stops
#   any model     + unknown architecture          -> error, the build stops
#
# The message is printed on stdout ( main.sh shows it with the right smiley ), the exit code says what to do :
#   0 -> the build goes on ( with a warning if something was printed )
#   1 -> the build stops

import os
import csv
import sys
import argparse

# The architectures, written once : every tool has its own name for the same architecture.
# The project name ( the key ) is used in the names of the images and of the caches.
#   deb    -> the name used by Debian ( debootstrap --arch, dpkg )
#   qemu   -> the name of the qemu-<name>-static binary used in the chroot
#   kernel -> the name used by the kernel ( make ARCH= )
#   status -> "supported" : an image can be built
#             "recognized" : the architecture exists, but the project can't build an image for it yet
archs_table = {
    'armel':   {'deb': 'armel',   'qemu': 'arm',     'kernel': 'arm',   'status': 'supported'},
    'armhf':   {'deb': 'armhf',   'qemu': 'arm',     'kernel': 'arm',   'status': 'supported'},
    'aarch64': {'deb': 'arm64',   'qemu': 'aarch64', 'kernel': 'arm64', 'status': 'supported'},
    'riscv64': {'deb': 'riscv64', 'qemu': 'riscv64', 'kernel': 'riscv', 'status': 'recognized'},
    'x86_64':  {'deb': 'amd64',   'qemu': 'x86_64',  'kernel': 'x86',   'status': 'recognized'},
}

# The other names the user can type : they are converted to the project name
archs_aliases = {
    'arm64': 'aarch64',
    'amd64': 'x86_64',
    'armv6l': 'armel',
    'armv7l': 'armhf',
}

# The known configurations : the reference, in the same order as construction_cfg.csv ( ID, then architecture, then models ).
# The CSV files can't contradict it. Source : https://www.raspberrypi.com/documentation/linux/kernel/building.html
known_cfgs = {
    1: ('armel',   ('RPi1', 'cm1', 'zero', 'zerow')),                               # bcmrpi_defconfig, kernel
    2: ('armhf',   ('RPi2', 'RPi3', 'RPi3+', 'cm3', 'cm3+', 'zero2w')),             # bcm2709_defconfig, kernel7
    3: ('armhf',   ('RPi4', '400', 'cm4', 'cm4s')),                                 # bcm2711_defconfig, kernel7l
    4: ('aarch64', ('RPi3', 'RPi3+', 'cm3', 'cm3+', 'zero2w', 'RPi4', '400', 'cm4', 'cm4s')),  # bcm2711_defconfig, kernel8
    5: ('aarch64', ('RPi5', '500', '500+', 'cm5')),                                 # bcm2712_defconfig, kernel_2712
}

# The known configurations that only work with some kernels : a warning is shown when they are used.
# The build still goes on : main.sh checks after the cloning that the defconfig exists in the kernel branch.
known_cfgs_notes = {
    3: "The 32-bit {model} needs a kernel older than 6.18 ( bcm2711_defconfig was removed for arm ) : set rpi-6.12.y ( or older ) in repos_lst.csv.",
}

# The architecture used when -a isn't given ( 64-bit when the model has it )
known_defaults = {}

for model in ('RPi1', 'cm1', 'zero', 'zerow'):
    known_defaults[model] = 'armel'

known_defaults['RPi2'] = 'armhf'

for model in ('RPi3', 'RPi3+', 'cm3', 'cm3+', 'zero2w', 'RPi4', '400', 'cm4', 'cm4s', 'RPi5', '500', '500+', 'cm5'):
    known_defaults[model] = 'aarch64'

# The same information, by model : { model : { 'default' : arch, 'cfgs' : { arch : ID } } }
known_models = {}

for cfg_id, (cfg_arch, cfg_models) in known_cfgs.items():
    for model in cfg_models:
        known_models.setdefault(model, {'default': known_defaults[model], 'cfgs': {}})['cfgs'][cfg_arch] = cfg_id


def arch_name(arch):

    # the name typed by the user ( or written in a CSV ) is converted to the project name
    arch = arch.strip()
    return archs_aliases.get(arch, arch)


def csv_reading(csv_file, columns):

    # the lines of the CSV, with their line number in the file ( the header is the line 1 )
    try:
        with open(csv_file, 'r', newline='', encoding='utf-8') as f:
            reader = csv.DictReader(f)

            if reader.fieldnames is None:
                return False, f"The file {csv_file} is empty"

            missing_clmns = set(columns) - set(reader.fieldnames)

            if missing_clmns:
                return False, f"The file {csv_file} has missing columns : {', '.join(sorted(missing_clmns))}"

            rows = []

            for row in reader:
                if any((value or '').strip() for value in row.values()):
                    rows.append((reader.line_num, {c: (row.get(c) or '').strip() for c in columns}))

            return True, rows

    except FileNotFoundError:
        return False, f"The file {csv_file} looks missing"

    except Exception as ecsv:
        return False, f"There's an issue with the file {csv_file} : {ecsv}"


def build_cfgs_checking(cfg_rows, cfg_file):

    # construction_cfg.csv : an ID is unique, its architecture exists and its kernel architecture matches
    cfgs = {}
    errors = []

    for line, row in cfg_rows:
        arch = arch_name(row['ARCH'])

        if not row['ID'].isdigit():
            errors.append(f"{cfg_file}, line {line} : the ID '{row['ID']}' isn't a number")

        elif int(row['ID']) in cfgs:
            errors.append(f"{cfg_file}, line {line} : the ID {row['ID']} is used twice")

        elif arch not in archs_table:
            errors.append(f"{cfg_file}, line {line} : the architecture '{row['ARCH']}' is unknown")

        elif row['KDEV_ARCH'] != archs_table[arch]['kernel']:
            errors.append(f"{cfg_file}, line {line} : KDEV_ARCH should be '{archs_table[arch]['kernel']}' for {arch} ( not '{row['KDEV_ARCH']}' )")

        elif int(row['ID']) in known_cfgs and known_cfgs[int(row['ID'])][0] != arch:
            # the IDs of the known models can't change of architecture
            errors.append(f"{cfg_file}, line {line} : the ID {row['ID']} is the {known_cfgs[int(row['ID'])][0]} configuration of the known models, not {arch}")

        else:
            cfgs[int(row['ID'])] = {'arch': arch, 'defconfig': row['DEFCONFIG']}

    return cfgs, errors


def models_checking(models_rows, models_file, cfgs, cfg_file):

    # rpi_models.csv : every line is checked, even the lines of the other models.
    # A wrong line is found now, not in the middle of another build.
    models = {}
    errors = []

    for line, row in models_rows:
        model = row['MODEL']
        arch = arch_name(row['ARCH'])
        where = f"{models_file}, line {line}"

        if not model:
            errors.append(f"{where} : the model is empty")

        elif arch not in archs_table:
            errors.append(f"{where} : the architecture '{row['ARCH']}' is unknown")

        elif archs_table[arch]['status'] != 'supported':
            errors.append(f"{where} : the architecture {arch} isn't supported yet")

        elif not row['CFG_ID'].isdigit() or int(row['CFG_ID']) not in cfgs:
            errors.append(f"{where} : the CFG_ID '{row['CFG_ID']}' doesn't exist in {cfg_file}")

        elif cfgs[int(row['CFG_ID'])]['arch'] != arch:
            errors.append(f"{where} : the CFG_ID {row['CFG_ID']} is for {cfgs[int(row['CFG_ID'])]['arch']}, not {arch}")

        elif arch in models.get(model, {}):
            errors.append(f"{where} : {model} {arch} is written twice")

        elif model in known_models and known_models[model]['cfgs'].get(arch) != int(row['CFG_ID']):
            known_cfg = known_models[model]['cfgs'].get(arch)

            if known_cfg is None:
                errors.append(f"{where} : the {model} doesn't support {arch} ( only {', '.join(known_models[model]['cfgs'])} )")

            else:
                errors.append(f"{where} : the {model} {arch} uses the CFG_ID {known_cfg}, not {row['CFG_ID']}")

        else:
            models.setdefault(model, {})[arch] = int(row['CFG_ID'])

    return models, errors


def rpi_checking(rpi_m, rpi_arch, models, cfgs, cfg_file, models_file):

    # returns ( ok, message, architecture, cfg_id )
    if rpi_arch:
        arch = arch_name(rpi_arch)

        if arch not in archs_table:
            supported = ', '.join(a for a in archs_table if archs_table[a]['status'] == 'supported')
            return False, f"The architecture '{rpi_arch}' doesn't exist. The supported architectures are : {supported}", None, None

        elif archs_table[arch]['status'] != 'supported':
            return False, f"The architecture {arch} is recognized, but the project can't build an image for it yet.", None, None

    else:
        arch = None

    if rpi_m in known_models:
        # known model : the code is the reference
        model_cfgs = known_models[rpi_m]['cfgs']
        arch = arch or known_models[rpi_m]['default']

        if arch not in model_cfgs:
            return False, f"The {rpi_m} doesn't support {arch}. It supports : {', '.join(model_cfgs)}", None, None

        # some configurations only work with some kernels : the user is warned, the build goes on
        msg = known_cfgs_notes.get(model_cfgs[arch], "").format(model=rpi_m)
        return True, msg, arch, model_cfgs[arch]

    elif rpi_m in models:
        # unknown model, but described in the CSV : the build is possible, nothing is guaranteed
        model_cfgs = models[rpi_m]

        if not arch:

            # no -a : the only architecture of the model, or the user has to choose
            if len(model_cfgs) == 1:
                arch = next(iter(model_cfgs))

            else:
                return False, f"The {rpi_m} isn't a known model and has several architectures : choose one with -a ( {', '.join(model_cfgs)} )", None, None

        if arch not in model_cfgs:
            return False, (f"The {rpi_m} isn't a known model and {models_file} has no {arch} line for it.\n"
                           f"       Add a line '<CFG_ID>,{arch},{rpi_m}' ( the CFG_ID is an ID of {cfg_file} )."), None, None

        cfg_id = model_cfgs[arch]
        msg = (f"The {rpi_m} isn't a known model : the build is possible, but nothing is guaranteed.\n"
               f"       Make sure the configuration {cfg_id} of {cfg_file} ( {cfgs[cfg_id]['defconfig']} ) is the right one to build its kernel.")
        return True, msg, arch, cfg_id

    else:
        known = ' '.join(known_models)
        return False, (f"The {rpi_m} isn't a known model. The known models are :\n"
                       f"       {known}\n"
                       f"       To build an image for another model, add a line '<CFG_ID>,<architecture>,{rpi_m}' in {models_file}."), None, None


def main():
    pargv = argparse.ArgumentParser()
    pargv.add_argument('-m', '--models', required=True,
                       help='csv list of the raspberry pi models')

    pargv.add_argument('-b', '--buildcfg', required=True,
                       help='csv list of the cross-compile configurations')

    pargv.add_argument('-r', '--raspberry', default='',
                       help='raspberry pi model')

    pargv.add_argument('-a', '--architecture', default='',
                       help='architecture to use ( the default one of the model if empty )')

    pargv.add_argument('-s', '--shellvarsf', default='',
                       help='where to store shell variables')

    pargv.add_argument('-l', '--list', action='store_true',
                       help='list the models and their architectures ( model|default architecture|architectures ), for the menu')

    argv = pargv.parse_args()
    models_file = os.path.basename(argv.models)
    cfg_file = os.path.basename(argv.buildcfg)

    if not argv.list and (not argv.raspberry or not argv.shellvarsf):
        print("The model ( -r ) and the file of the shell variables ( -s ) are required")
        sys.exit(1)

    if argv.shellvarsf and os.path.exists(argv.shellvarsf):
        os.remove(argv.shellvarsf)

    file_ok, cfg_rows = csv_reading(argv.buildcfg, ('ID', 'ARCH', 'KDEV_ARCH', 'DEFCONFIG'))

    if not file_ok:
        print(cfg_rows)
        sys.exit(1)

    file_ok, models_rows = csv_reading(argv.models, ('MODEL', 'ARCH', 'CFG_ID'))

    if not file_ok:
        print(models_rows)
        sys.exit(1)

    # construction_cfg.csv first : the lines of rpi_models.csv point to its IDs
    cfgs, csv_errors = build_cfgs_checking(cfg_rows, cfg_file)

    if not csv_errors:
        models, csv_errors = models_checking(models_rows, models_file, cfgs, cfg_file)

    if csv_errors:
        print("The CSV files have mistakes :\n       " + "\n       ".join(csv_errors))
        sys.exit(1)

    if argv.list:
        # the known models first ( in the order of the code ), then the models only described in the CSV
        for model, infos in known_models.items():
            print(f"{model}|{infos['default']}|{' '.join(infos['cfgs'])}")

        for model, model_cfgs in models.items():
            if model not in known_models:
                # an unknown model with one architecture has a default one, otherwise the user chooses
                default = next(iter(model_cfgs)) if len(model_cfgs) == 1 else ''
                print(f"{model}|{default}|{' '.join(model_cfgs)}")

        sys.exit(0)

    rpi_ok, msg, arch, cfg_id = rpi_checking(argv.raspberry, argv.architecture, models, cfgs, cfg_file, models_file)

    if not rpi_ok:
        print(msg)
        sys.exit(1)

    sh_vars = [
        f'arch="{arch}"',
        f'deb_arch="{archs_table[arch]["deb"]}"',
        f'qemu_arch="{archs_table[arch]["qemu"]}"',
        f'cfg_id="{cfg_id}"',
    ]

    try:
        with open(argv.shellvarsf, 'w', encoding='utf-8') as out:
            out.write("\n".join(sh_vars) + "\n")

    except Exception as evars:
        print(f"I can't write the file {argv.shellvarsf} : {evars}")
        sys.exit(1)

    if msg:
        print(msg)


if __name__ == "__main__":
    main()
