#!/usr/bin/env bash
# ==================================================================================
# SolidGroundUX Management Console Modules - Manage MySQL
# ----------------------------------------------------------------------------------
# Metadata:
#   Version     : 2.2
#   Build       : development-v0.4.2
#   Shortname   : MANAGE_MYSQL
#   Source      : manage-mysql.sh
#   Type        : script
#   Group       : Modules
#   Subgroup    : MySQL
#   Purpose     : Install, configure, manage, validate, and inspect MySQL
#
# Description:
#   Install, configure, manage, validate, and inspect MySQL.
#
# Usage:
#   Run the executable from its shell command (or installed wrapper):
#   ```bash
#   manage-mysql --action status
#   manage-mysql --dryrun --action storage
#   ```
#
#   Script-specific options:
#   - `--action NAME`, `-a`: Management action (supported actions: `prepare`, `repository`, `install`, `configure`, `storage`, `network`, `memory`, `access`, `service`, `firewall`, `tools`, `validate`, `status`, `logs`, `backup`).
#
# Attribution:
#   Developers    : Mark Fieten
#   Company       : Testadura Consultancy
#   Client        : -
#   Copyright     : © 2025 - 2026 Testadura Consultancy
#   License       : Licensed under the Testadura Non-Commercial License (TD-NC) v1.1.
# ==================================================================================
set -uo pipefail

# - Bootstrap ----------------------------------------------------------------------
    # fn: _framework_locator
        # Purpose:
        #   Determine the filesystem root of the currently executing SolidGroundUX tree
        #   from the script's physical path, then load the executable runtime library.
        #
        # Behavior:
        #   - Resolves the physical path of the executing script.
        #   - Treats usr, etc, and var as the canonical top-level SolidGroundUX tree roots.
        #   - Uses the last occurrence of one of those path components to determine the
        #     active filesystem root.
        #   - Resolves production scripts beneath /usr, /etc, or /var to root (/).
        #   - Resolves staged/development trees to the path prefix preceding the detected
        #     usr, etc, or var component.
        #   - Loads sgnd-exe-common.sh from the resolved framework root when available.
        #   - For staged/development trees where the executable common library is not
        #     present, falls back to the installed framework copy without changing
        #     SGND_FRAMEWORK_ROOT.
        #
        # Globals (write):
        #   SGND_FRAMEWORK_ROOT
        #
        # Output:
        #   Writes fatal bootstrap errors to stderr using printf because framework UI
        #   helpers are not available until sgnd-exe-common.sh has been loaded.
        #
        # Returns:
        #   0 when the framework root was resolved and executable common library loaded.
        #   126 when the script path cannot be resolved, no canonical root component can
        #   be found, or the executable common library is unreadable.
        #
        # Usage:
        #   ```bash
        #   _framework_locator || return $?
        #   ```
    _framework_locator() {
        local script_file=""
        local path_without_root=""
        local component=""
        local framework_root=""
        local exe_common=""
        local index=0
        local root_index=-1
        local -a path_parts=()

        script_file="$(readlink -f "${BASH_SOURCE[0]}")" || {
            printf 'FATAL: Cannot resolve executable path: %s\n' "${BASH_SOURCE[0]}" >&2
            return 126
        }

        path_without_root="${script_file#/}"
        IFS='/' read -r -a path_parts <<< "$path_without_root"

        for index in "${!path_parts[@]}"; do
            component="${path_parts[$index]}"
            case "$component" in
                usr|etc|var)
                    root_index=$index
                    ;;
            esac
        done

        if (( root_index < 0 )); then
            printf 'FATAL: Cannot determine SolidGroundUX framework root from: %s\n' "$script_file" >&2
            return 126
        fi

        if (( root_index == 0 )); then
            framework_root="/"
        else
            framework_root=""
            for (( index=0; index<root_index; index++ )); do
                framework_root+="/${path_parts[$index]}"
            done
        fi

        SGND_FRAMEWORK_ROOT="$framework_root"

        if [[ "$SGND_FRAMEWORK_ROOT" == "/" ]]; then
            exe_common="/usr/local/lib/solidgroundux/common/sgnd-exe-common.sh"
        else
            exe_common="${SGND_FRAMEWORK_ROOT%/}/usr/local/lib/solidgroundux/common/sgnd-exe-common.sh"

            if [[ ! -r "$exe_common" ]]; then
                exe_common="/usr/local/lib/solidgroundux/common/sgnd-exe-common.sh"
            fi
        fi

        [[ -r "$exe_common" ]] || {
            printf 'FATAL: Cannot read executable common library: %s\n' "$exe_common" >&2
            return 126
        }

        # shellcheck source=/dev/null
        source "$exe_common"
    }
# - Script metadata ----------------------------------------------------------------
    SGND_SCRIPT_FILE="$(readlink -f "${BASH_SOURCE[0]}")"
    SGND_SCRIPT_DIR="$(cd -- "$(dirname -- "$SGND_SCRIPT_FILE")" && pwd)"
    SGND_SCRIPT_BASE="$(basename -- "$SGND_SCRIPT_FILE")"
    SGND_SCRIPT_NAME="${SGND_SCRIPT_BASE%.sh}"
# - Framework integration -----------------------------------------------------------
    SGND_USING=(sgnd-datatable.sh sgnd-menu.sh)
    SGND_ARGS_SPEC=(
        "action|a|enum|ACTION|Management action||prepare,repository,install,configure,storage,network,memory,access,service,firewall,tools,validate,status,logs,backup"
    )
    SGND_SCRIPT_EXAMPLES=(
        "  $SGND_SCRIPT_NAME --action status"
        "  $SGND_SCRIPT_NAME --dryrun --action storage"
    )
    SGND_SCRIPT_GLOBALS=()
    SGND_STATE_VARIABLES=()
    SGND_ON_EXIT_HANDLERS=()
    SGND_STATE_SAVE=0


# - Role constants and helpers ------------------------------------------------------
DB_SERVICE=mysql.service
DB_PACKAGE=mysql-server
DB_OVERRIDE=/etc/mysql/mysql.conf.d/99-solidgroundux.cnf

# fn: _db_run_write
    # Returns: Command status, or zero for a dry run.
    # Usage: _db_run_write systemctl start mysql.service
_db_run_write() {
    if (( ${FLAG_DRYRUN:-0} )); then sayinfo "DRYRUN: $(printf '%q ' "$@")"; else saydebug "Executing: $(printf '%q ' "$@")"; sudo "$@"; fi
}
# fn: _db_installed
    # Returns: Zero when the server metapackage is installed.
    # Usage: _db_installed
_db_installed() { dpkg-query -W -f='${Status}' mysql-server 2>/dev/null | grep -qx 'install ok installed'; }
# fn: _db_sql
    # Returns: SQL client status; reads statements from stdin.
    # Usage: printf 'SELECT 1;\n' | _db_sql
_db_sql() { sudo mysql --no-defaults --protocol=socket --batch --skip-column-names; }
# fn: _db_require_ubuntu
    # Returns: Zero for supported platform and no conflicting installed packages.
    # Usage: _db_require_ubuntu
_db_require_ubuntu() {
    local ID VERSION_ID
    source /etc/os-release
    [[ "$ID" == ubuntu && "$VERSION_ID" == 26.04 ]] || { sayfail 'Ubuntu 26.04 required for v0.4.2.'; return 1; }
    if dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' | grep -E '^ii  (mariadb-server|mariadb-client|percona-server)' ; then
        sayfail 'Conflicting database packages detected.'; return 1
    fi
    return 0
}
# fn: _db_repository
    # Returns: APT refresh and candidate validation status.
    # Usage: _db_repository
_db_repository() {
    sayinfo 'Checking supported platform and package conflicts'
    _db_require_ubuntu || { sayfail "_db_repository: _db_require_ubuntu check or operation failed."; return 1; }
    local policy='' candidate='' rc=0
    _db_run_write apt-get update || { rc=$?; sayfail "APT refresh failed (exit $rc)."; return "$rc"; }
    policy=$(LC_ALL=C apt-cache policy mysql-server) || { rc=$?; sayfail "APT policy lookup failed (exit $rc)."; return "$rc"; }
    printf '%s\n' "$policy"
    candidate=$(awk '$1 == "Candidate:" {print $2}' <<< "$policy")
    if [[ ! "$candidate" =~ ^([0-9]+:)?8\.4\. ]]; then
        sayfail "Expected MySQL 8.4 candidate; found: ${candidate:-missing}."
        return 1
    fi
    sayok "MySQL package candidate validated: $candidate"
    return 0
}
# fn: _db_validate
    # Returns: Zero only when local SQL and automatic startup succeed.
    # Usage: _db_validate
_db_validate() {
    sayinfo 'Checking package, service state and automatic startup'
    _db_installed && systemctl is-active --quiet "$DB_SERVICE" && systemctl is-enabled --quiet "$DB_SERVICE" || { sayfail 'Package or service validation failed.'; return 1; }
    [[ "$(printf 'SELECT 1;\n' | _db_sql)" == 1 ]] || { sayfail 'Local authenticated SQL failed.'; return 1; }
    sayok 'Local SQL and startup validation passed. Remote validation remains required.'
}
# fn: _db_status
    # Returns: SQL status when installed; zero otherwise.
    # Usage: _db_status
_db_status() {
    saystart "Package information"
    apt-cache policy mysql-server || { sayfail "Cannot read package policy."; return 1; }
    saystart "Service status"
    printf "Service: %s\n" "$(systemctl is-active "$DB_SERVICE")"
    _db_installed || return 0
    saystart "Effective configuration and provenance"
    printf "SELECT 'Version', VERSION() UNION ALL SELECT 'Data directory', @@datadir UNION ALL SELECT 'Port', @@port UNION ALL SELECT 'Bind address', @@bind_address UNION ALL SELECT 'Buffer pool MiB', @@innodb_buffer_pool_size DIV 1048576;\nSELECT VARIABLE_NAME, VARIABLE_SOURCE, VARIABLE_PATH FROM performance_schema.variables_info WHERE VARIABLE_NAME IN ('bind_address','port','innodb_buffer_pool_size');\n" | _db_sql
    saystart "Physical storage"
    sudo findmnt -T /var/lib/mysql
}
# fn: _db_storage
    # Purpose: Move an initialized default data directory to persistent mounted storage.
    # Behavior: Retains the original files beneath the bind mount; never formats disks.
    # Returns: Zero after SQL and mount verification; nonzero on failure.
    # Usage: _db_storage
_db_storage() {
    local path='' mount='' answer=NO old='' fstab='' drop=/etc/systemd/system/mysql.service.d/99-solidgroundux-storage.conf
    sayinfo 'Inspecting storage devices and current mount'
    lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINTS
    sudo findmnt -T /var/lib/mysql || { sayfail "_db_storage: sudo check or operation failed."; return 1; }
    _db_installed || { sayinfo 'Select storage during Prepare / Install.'; return 1; }
    old=$(printf 'SELECT @@datadir;\n' | _db_sql) || { sayfail "_db_storage: validation or operation failed."; return 1; }
    [[ "$old" == /var/lib/mysql/ ]] || { sayfail 'Nonstandard data directory; migration refused.'; return 1; }
    if findmnt -M /var/lib/mysql >/dev/null; then
        sayinfo 'Dedicated mount already configured; verifying existing storage.'
        _db_validate; return $?
    fi
    ask --label 'Data directory on an existing persistent mounted filesystem' --var path --default /var/lib/mysql --back || {
        local input_rc=$?
        if (( input_rc == 1 )); then mysql_cancelled=1; return 0; fi
        sayfail "Input unavailable (exit $input_rc)."
        return "$input_rc"
    }
    if [[ "$path" == /var/lib/mysql ]]; then _db_validate; return $?; fi
    [[ "$path" =~ ^/[a-zA-Z0-9_./-]+$ && "$(realpath -m "$path")" == "$path" ]] || { sayfail "_db_storage: [[ check or operation failed."; return 1; }
    mount=$(findmnt -n -o TARGET -T "$(dirname "$path")") || { sayfail "_db_storage: validation or operation failed."; return 1; }
    [[ "$mount" != / && "$mount" != "$path" && "$mount" =~ ^/[a-zA-Z0-9_./-]+$ ]] || { sayfail 'Select a subdirectory on a mounted data filesystem.'; return 1; }
    findmnt --fstab --mountpoint "$mount" >/dev/null || { sayfail "_db_storage: findmnt check or operation failed."; return 1; }
    ! findmnt --fstab --mountpoint /var/lib/mysql >/dev/null || { sayfail "_db_storage: ! check or operation failed."; return 1; }
    ! sudo test -e "$drop" || { sayfail "_db_storage: ! check or operation failed."; return 1; }
    if sudo test -e "$path"; then
        sudo test -d "$path" || { sayfail "_db_storage: sudo check or operation failed."; return 1; }
        [[ -z "$(sudo find "$path" -mindepth 1 -maxdepth 1 -print -quit)" ]] || { sayfail 'Destination not empty.'; return 1; }
    fi
    ask_decision --label "Stop MySQL and copy data to $path? Original files retained." --choices 'Yes|Y,No|N,Cancel|C|Q' --default No --var answer || {
        local input_rc=$?
        if (( input_rc == 1 )); then mysql_cancelled=1; return 0; fi
        sayfail "Input unavailable (exit $input_rc)."
        return "$input_rc"
    }
    [[ "$answer" == YES ]] || { mysql_cancelled=1; return 0; }
    if (( ${FLAG_DRYRUN:-0} )); then sayinfo "DRYRUN: copy data and bind mount $path"; return 0; fi
    sayinfo 'Backing up mount configuration before migration'
    fstab=$(sudo mktemp /var/tmp/sgnd-mysql-fstab.XXXXXX) || { sayfail "_db_storage: validation or operation failed."; return 1; }
    sudo cp -a /etc/fstab "$fstab" || { sayfail "_db_storage: sudo check or operation failed."; return 1; }
    sayinfo 'Stopping service, copying data and establishing persistent mount'
    if sudo mkdir -p "$path" && sudo systemctl stop "$DB_SERVICE" &&
       sudo cp -a /var/lib/mysql/. "$path/" &&
       sudo chown --reference=/var/lib/mysql "$path" && sudo chmod --reference=/var/lib/mysql "$path" &&
       printf '%s /var/lib/mysql none bind,x-systemd.requires-mounts-for=%s 0 0\n' "$path" "$mount" | sudo tee -a /etc/fstab >/dev/null &&
       sudo mkdir -p "$(dirname "$drop")" &&
       printf '[Unit]\nRequiresMountsFor=/var/lib/mysql\nConditionPathIsMountPoint=/var/lib/mysql\n' | sudo tee "$drop" >/dev/null &&
       sudo systemctl daemon-reload && sudo mount /var/lib/mysql && sudo systemctl start "$DB_SERVICE" && _db_validate; then
        sudo rm -f "$fstab"; sayok 'Storage migration verified; original files retained beneath mount.'; return 0
    fi
    sayfail 'Migration failed; attempting rollback.'
    sudo systemctl stop "$DB_SERVICE" || { sayfail "_db_storage: sudo check or operation failed."; return 1; }
    if findmnt -M /var/lib/mysql >/dev/null; then sudo umount /var/lib/mysql || { sayfail "_db_storage: if check or operation failed."; return 1; }; fi
    sudo cp -a "$fstab" /etc/fstab && sudo rm -f "$drop" && sudo systemctl daemon-reload && sudo systemctl start "$DB_SERVICE" || { sayfail "Rollback failed; fstab backup: $fstab"; return 1; }
    sayfail 'Original storage restored; destination copy retained.'; return 1
}
# fn: _db_config_write
    # Purpose: Apply a managed configuration and recover the previous file on failure.
    # Arguments: $1 complete configuration text.
    # Returns: Zero on successful validation and restart.
    # Usage: _db_config_write "$config"
_db_config_write() {
    local config="$1" old='' had=0 vendor=/etc/mysql/mysql.conf.d/mysqld.cnf backup='' expected='' actual='' key='' value='' sql='' changed=0
    if (( ${FLAG_DRYRUN:-0} )); then printf 'DRYRUN: %s\n%s\n' "$DB_OVERRIDE" "$config"; return 0; fi
    if sudo test -e "$DB_OVERRIDE"; then old=$(sudo cat "$DB_OVERRIDE") || { sayfail "_db_config_write: if check or operation failed."; return 1; }; had=1; fi
    sayinfo 'Backing up vendor configuration'
    backup=$(sudo mktemp /var/tmp/sgnd-mysql-config.XXXXXX) || { sayfail "_db_config_write: validation or operation failed."; return 1; }
    sudo cp -a "$vendor" "$backup" || { sayfail "_db_config_write: sudo check or operation failed."; return 1; }
    # Only neutralize known managed directives in the vendor mysqld section.
    if sudo grep -Eq '^[[:space:]]*(bind[-_]address|port|mysqlx|innodb[-_]buffer[-_]pool[-_]size)[[:space:]]*=' "$vendor"; then
        sayinfo 'Neutralizing conflicting vendor directives'
        sudo sed -i -E '/^\[mysqld\]/,/^\[/{s/^([[:space:]]*(bind[-_]address|port|mysqlx|innodb[-_]buffer[-_]pool[-_]size)[[:space:]]*=.*)$/# SGND managed: \1/;}' "$vendor" || { sayfail "_db_config_write: sudo check or operation failed."; return 1; }
        changed=1
    fi
    if [[ "$old" != "$config" ]]; then changed=1; fi
    # Verify all managed settings, not merely the one selected in the menu.
    sayinfo 'Comparing persisted configuration with effective SQL values'
    for key in bind-address port innodb_buffer_pool_size mysqlx; do
        value=$(awk -F= -v k="$key" '$1==k {print $2}' <<< "$config")
        [[ -n "$value" ]] || continue
        case "$key" in
            bind-address) sql=bind_address;;
            innodb_buffer_pool_size) sql=$key; value=$(( ${value%M} * 1048576 ));;
            mysqlx) continue;;
            *) sql=$key;;
        esac
        saydebug "Expected $key: $value"
        expected+="$value"$'\n'
        actual+="$(printf 'SELECT @@%s;\n' "$sql" | _db_sql)"$'\n'
    done
    saydebug "Effective values: ${actual//$'\n'/, }"
    if (( ! changed )) && [[ "$actual" == "$expected" ]]; then
        sudo rm -f "$backup"; sayok 'Configuration unchanged and effective; no restart required.'; return 0
    fi
    sayinfo 'Writing managed configuration, validating syntax and restarting service'
    if printf '%s\n' "$config" | sudo tee "$DB_OVERRIDE" >/dev/null && sudo mysqld --validate-config && sudo systemctl restart "$DB_SERVICE"; then
        actual=''
        for key in bind-address port innodb_buffer_pool_size; do
            value=$(awk -F= -v k="$key" '$1==k {print $2}' <<< "$config")
            [[ -n "$value" ]] || continue
            sql=${key//-/_}
            actual+="$(printf 'SELECT @@%s;\n' "$sql" | _db_sql)"$'\n'
        done
        if [[ "$actual" == "$expected" ]]; then sudo rm -f "$backup"; sayok 'Effective configuration verified.'; return 0; fi
        sayfail 'Effective configuration differs from requested values.'
    fi
    sayinfo 'Restoring previous configuration after failure'
    sudo cp -a "$backup" "$vendor" || { sayfail "Restore vendor configuration from $backup"; return 1; }
    if (( had )); then printf '%s\n' "$old" | sudo tee "$DB_OVERRIDE" >/dev/null || return 1; else sudo rm -f "$DB_OVERRIDE" || return 1; fi
    sudo systemctl restart "$DB_SERVICE" || { sayfail 'Rollback restart failed.'; return 1; }
    sudo rm -f "$backup"
    sayfail 'Configuration failed; previous configuration restored.'; return 1
}

# fn: _db_prepare
    # Purpose: Install a fresh MySQL instance, optionally on a mounted data filesystem.
    # Behavior: Refuses existing data and never formats storage. Uses a bind mount to retain vendor paths and AppArmor policy.
    # Returns: Zero on success or cancellation, nonzero on failure.
    # Usage: _db_prepare
_db_prepare() {
    local path=/var/lib/mysql pool=2048 answer=NO mount='' config=''
    sayinfo 'Checking supported platform and package conflicts'
    _db_require_ubuntu || { sayfail "_db_prepare: _db_require_ubuntu check or operation failed."; return 1; }
    if _db_installed; then _db_status; sayinfo 'Existing installation: use individual configuration actions.'; return 0; fi
    if dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' | grep -E '^i.  mysql-server' ; then sayfail 'Partial or existing server installation; inspect manually.'; return 1; fi
    ask --label 'Data directory (existing mounted filesystem subdirectory or default)' --var path --default "$path" --back || {
        local input_rc=$?
        if (( input_rc == 1 )); then mysql_cancelled=1; return 0; fi
        sayfail "Input unavailable (exit $input_rc)."
        return "$input_rc"
    }
    ask --label 'InnoDB buffer pool MiB' --var pool --default "$pool" --back || {
        local input_rc=$?
        if (( input_rc == 1 )); then mysql_cancelled=1; return 0; fi
        sayfail "Input unavailable (exit $input_rc)."
        return "$input_rc"
    }
    _db_check_memory "$pool" || { sayfail "_db_prepare: _db_check_memory check or operation failed."; return 1; }
    [[ "$path" =~ ^/[a-zA-Z0-9_./-]+$ && "$(realpath -m "$path")" == "$path" ]] || { sayfail "_db_prepare: [[ check or operation failed."; return 1; }
    if sudo test -d /var/lib/mysql && [[ -n "$(sudo find /var/lib/mysql -mindepth 1 -maxdepth 1 -print -quit)" ]]; then sayfail 'Existing default data directory is not empty.'; return 1; fi
    if [[ "$path" != /var/lib/mysql ]]; then
        mount=$(findmnt -n -o TARGET -T "$(dirname "$path")") || { sayfail "_db_prepare: validation or operation failed."; return 1; }
        [[ "$mount" =~ ^/[a-zA-Z0-9_./-]+$ && "$mount" != / && "$mount" != "$path" ]] || { sayfail 'Select a subdirectory on a mounted data filesystem.'; return 1; }
        findmnt --fstab --mountpoint "$mount" >/dev/null || { sayfail 'Data filesystem must be persistent in fstab.'; return 1; }
        if sudo test -e "$path"; then sudo test -d "$path" || { sayfail "_db_prepare: if check or operation failed."; return 1; }; [[ -z "$(sudo find "$path" -mindepth 1 -maxdepth 1 -print -quit)" ]] || { sayfail 'Selected directory is not empty.'; return 1; }; fi
        ! findmnt -M /var/lib/mysql >/dev/null || { sayfail "_db_prepare: ! check or operation failed."; return 1; }
        ! findmnt --fstab --mountpoint /var/lib/mysql >/dev/null || { sayfail "_db_prepare: ! check or operation failed."; return 1; }
    fi
    ask_decision --label "Install MySQL 8.4 with data at $path and ${pool} MiB pool?" --choices 'Yes|Y,No|N,Cancel|C|Q' --default No --var answer || {
        local input_rc=$?
        if (( input_rc == 1 )); then mysql_cancelled=1; return 0; fi
        sayfail "Input unavailable (exit $input_rc)."
        return "$input_rc"
    }
    [[ "$answer" == YES ]] || { mysql_cancelled=1; return 0; }
    _db_repository || { sayfail "_db_prepare: _db_repository check or operation failed."; return 1; }
    if (( ${FLAG_DRYRUN:-0} )); then sayinfo "DRYRUN: prepare storage $path, install mysql-server, configure ${pool}M, validate"; return 0; fi
    if [[ "$path" != /var/lib/mysql ]]; then
        sudo mkdir -p "$path" /var/lib/mysql || { sayfail "_db_prepare: sudo check or operation failed."; return 1; }
        printf '%s /var/lib/mysql none bind,x-systemd.requires-mounts-for=%s 0 0\n' "$path" "$mount" | sudo tee -a /etc/fstab >/dev/null || { sayfail "_db_prepare: printf check or operation failed."; return 1; }
        sudo systemctl daemon-reload && sudo mount /var/lib/mysql || { sayfail "_db_prepare: sudo check or operation failed."; return 1; }
        sudo mkdir -p /etc/systemd/system/mysql.service.d || { sayfail "_db_prepare: sudo check or operation failed."; return 1; }
        printf '[Unit]\nRequiresMountsFor=/var/lib/mysql\nConditionPathIsMountPoint=/var/lib/mysql\n' | sudo tee /etc/systemd/system/mysql.service.d/99-solidgroundux-storage.conf >/dev/null || { sayfail "_db_prepare: printf check or operation failed."; return 1; }
    fi
    sayinfo 'Installing mysql-server using APT.'
    sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-remove mysql-server || { local rc=$?; sayfail "MySQL package installation failed (exit $rc)."; return "$rc"; }
    config=$(printf '[mysqld]\nbind-address=127.0.0.1\nport=3306\nmysqlx=OFF\ninnodb_buffer_pool_size=%sM' "$pool")
    _db_config_write "$config" || { sayfail "_db_prepare: _db_config_write check or operation failed."; return 1; }
    sudo systemctl enable "$DB_SERVICE" || { sayfail "_db_prepare: sudo check or operation failed."; return 1; }
    _db_validate
}
# fn: _db_check_memory
    # Purpose: Validate requested buffer pool against current guest memory.
    # Arguments: Requested and current pool sizes in MiB (current defaults to zero).
    # Returns: Zero when unchanged, reduced, or sufficient headroom exists.
    # Usage: _db_check_memory 2048 2048
_db_check_memory() {
    local requested="$1" current="${2:-0}" total='' available=''
    [[ "$requested" =~ ^[1-9][0-9]{0,5}$ ]] || { sayfail 'Invalid buffer pool size: enter positive integer MiB.'; return 1; }
    [[ "$current" =~ ^[0-9]+$ ]] || { sayfail 'Cannot determine current buffer pool size.'; return 1; }
    total=$(awk '/^MemTotal:/ {print int($2/1024)}' /proc/meminfo) || { sayfail 'Cannot read guest memory.'; return 1; }
    available=$(awk '/^MemAvailable:/ {print int($2/1024)}' /proc/meminfo) || { sayfail 'Cannot read available memory.'; return 1; }
    sayinfo "Buffer pool: current ${current} MiB; requested ${requested} MiB; guest total ${total} MiB; available ${available} MiB."
    if (( requested <= current )); then
        sayinfo 'No increase in allocation; skipping growth headroom check.'
        return 0
    fi
    [[ "$total" =~ ^[0-9]+$ && "$available" =~ ^[0-9]+$ ]] || { sayfail 'Guest memory information unavailable.'; return 1; }
    if (( requested + 1024 > total || requested - current > available )); then
        sayfail 'Insufficient current guest memory for growth and 1024 MiB reserve. Check VM ballooning or reduce the requested size.'
        return 1
    fi
    sayinfo 'Memory growth validation passed.'
    return 0
}
# fn: _db_change
    # Returns: Managed configuration update status.
    # Usage: _db_change memory
_db_change() {
    local mode="$1" config='' requested_pool='' port='' bind='' answer=NO current=''
    _db_installed || { sayfail "MySQL server is not installed."; return 1; }
    config=$(sudo cat "$DB_OVERRIDE") || { sayfail 'Managed configuration not found.'; return 1; }
    if [[ "$mode" == memory ]]; then
        current=$(printf 'SELECT @@innodb_buffer_pool_size DIV 1048576;\n' | _db_sql) || { sayfail 'Cannot query current buffer pool.'; return 1; }
        ask --label 'InnoDB buffer pool MiB' --var requested_pool --default "$current" --back || {
            local input_rc=$?
            if (( input_rc == 1 )); then mysql_cancelled=1; return 0; fi
            sayfail "Input unavailable (exit $input_rc)."
            return "$input_rc"
        }
        saydebug "Memory input: $(printf '%q' "$requested_pool")"
        _db_check_memory "$requested_pool" "$current" || { sayfail "Memory validation failed."; return 1; }
        if [[ $(awk -F= '$1=="innodb_buffer_pool_size" {print $2}' <<< "$config") != "${requested_pool}M" ]]; then
            config=$(printf '%s\n' "$config" | sed '/^innodb_buffer_pool_size=/d'); config+=$'\n'"innodb_buffer_pool_size=${requested_pool}M"
        fi
    else
        ask --label 'TCP port' --var port --default "$(printf 'SELECT @@port;\n' | _db_sql)" --back || {
            local input_rc=$?
            if (( input_rc == 1 )); then mysql_cancelled=1; return 0; fi
            sayfail "Input unavailable (exit $input_rc)."
            return "$input_rc"
        }
        ask --label 'Bind IPv4 address' --var bind --default "$(printf 'SELECT @@bind_address;\n' | _db_sql)" --back || {
            local input_rc=$?
            if (( input_rc == 1 )); then mysql_cancelled=1; return 0; fi
            sayfail "Input unavailable (exit $input_rc)."
            return "$input_rc"
        }
        [[ "$port" =~ ^[1-9][0-9]{0,4}$ ]] && (( port <= 65535 )) || { sayfail "Invalid TCP port; expected 1 through 65535."; return 1; }
        python3 -c 'import ipaddress,sys; ipaddress.IPv4Address(sys.argv[1])' "$bind" || { sayfail "Invalid IPv4 bind address."; return 1; }
        config=$(printf '%s\n' "$config" | sed '/^port=/d;/^bind-address=/d'); config+=$'\n'"port=$port"$'\n'"bind-address=$bind"
        saywarning 'Configure scoped firewall and administrator access before exposing the listener.'
    fi
    ask_decision --label 'Apply configuration?' --choices 'Yes|Y,No|N,Cancel|C|Q' --default No --var answer || {
        local input_rc=$?
        if (( input_rc == 1 )); then mysql_cancelled=1; return 0; fi
        sayfail "Input unavailable (exit $input_rc)."
        return "$input_rc"
    }
    [[ "$answer" == YES ]] || { mysql_cancelled=1; return 0; }
    _db_config_write "$config"
}
# fn: _db_network
    # Returns: Configuration status.
    # Usage: _db_network
_db_network() { _db_change network; }
# fn: _db_memory
    # Returns: Configuration status.
    # Usage: _db_memory
_db_memory() { _db_change memory; }
# fn: _db_configure
    # Returns: Network configuration status.
    # Usage: _db_configure
_db_configure() { _db_network; }
# fn: _db_firewall
    # Returns: Scoped UFW rule status.
    # Usage: _db_firewall
_db_firewall() {
    local client='' port='' answer=NO
    sayinfo 'Reading effective TCP port'
    port=$(printf 'SELECT @@port;\n' | _db_sql) || { sayfail "_db_firewall: validation or operation failed."; return 1; }
    ask --label 'Allowed IPv4 address or CIDR' --var client --back || {
        local input_rc=$?
        if (( input_rc == 1 )); then mysql_cancelled=1; return 0; fi
        sayfail "Input unavailable (exit $input_rc)."
        return "$input_rc"
    }
    client=$(python3 -c 'import ipaddress,sys; n=ipaddress.IPv4Network(sys.argv[1],strict=False); assert n.prefixlen>0; print(n)' "$client") || { sayfail "_db_firewall: validation or operation failed."; return 1; }
    ask_decision --label "Allow $client to TCP $port?" --choices 'Yes|Y,No|N,Cancel|C|Q' --default No --var answer || {
        local input_rc=$?
        if (( input_rc == 1 )); then mysql_cancelled=1; return 0; fi
        sayfail "Input unavailable (exit $input_rc)."
        return "$input_rc"
    }
    [[ "$answer" == YES ]] || { mysql_cancelled=1; return 0; }
    command -v ufw >/dev/null || { sayfail 'UFW unavailable.'; return 1; }
    _db_run_write ufw allow from "$client" to any port "$port" proto tcp
}
# fn: _db_access
    # Purpose: Create a scoped administrator without exposing credentials in argv.
    # Returns: SQL status; existing accounts are not reset.
    # Usage: _db_access
_db_access() {
    local client='' admin=sgnd_admin password='' confirm='' escaped='' answer=NO
    ask --label 'Allowed IPv4 address or CIDR' --var client --back || {
        local input_rc=$?
        if (( input_rc == 1 )); then mysql_cancelled=1; return 0; fi
        sayfail "Input unavailable (exit $input_rc)."
        return "$input_rc"
    }
    client=$(python3 -c 'import ipaddress,sys; n=ipaddress.IPv4Network(sys.argv[1],strict=False); assert n.prefixlen>0; print(n.network_address if n.prefixlen==32 else n)' "$client") || { sayfail "_db_access: validation or operation failed."; return 1; }
    ask --label 'Administrator username' --var admin --default "$admin" --back || {
        local input_rc=$?
        if (( input_rc == 1 )); then mysql_cancelled=1; return 0; fi
        sayfail "Input unavailable (exit $input_rc)."
        return "$input_rc"
    }
    [[ "$admin" =~ ^[a-zA-Z][a-zA-Z0-9_]{0,31}$ && "$admin" != root ]] || { sayfail "_db_access: [[ check or operation failed."; return 1; }
    ask_decision --label "Create privileged account $admin@$client?" --choices 'Yes|Y,No|N,Cancel|C|Q' --default No --var answer || {
        local input_rc=$?
        if (( input_rc == 1 )); then mysql_cancelled=1; return 0; fi
        sayfail "Input unavailable (exit $input_rc)."
        return "$input_rc"
    }
    [[ "$answer" == YES ]] || { mysql_cancelled=1; return 0; }
    if (( ${FLAG_DRYRUN:-0} )); then sayinfo 'DRYRUN: create scoped administrator'; return 0; fi
    sayinfo 'Collecting hidden administrator credentials'
    set +x
    while true; do
        IFS= read -rs -p 'Password: ' password </dev/tty || {
            printf '\n' >/dev/tty
            mysql_cancelled=1
            return 0
        }
        printf '\n' >/dev/tty
        IFS= read -rs -p 'Confirm: ' confirm </dev/tty || {
            printf '\n' >/dev/tty
            mysql_cancelled=1
            return 0
        }
        printf '\n' >/dev/tty
        if [[ -z "$password" || "$password" != "$confirm" ]]; then saywarning 'Empty password or confirmation mismatch; retry (Ctrl-D to cancel).'; continue; fi
        break
    done
    sayinfo 'Creating scoped TLS-required administrator'
    escaped=${password//\'/\'\'}
    printf "SET SESSION sql_mode='NO_BACKSLASH_ESCAPES'; CREATE USER '%s'@'%s' IDENTIFIED BY '%s' REQUIRE SSL; GRANT ALL PRIVILEGES ON *.* TO '%s'@'%s' WITH GRANT OPTION;\n" "$admin" "$client" "$escaped" "$admin" "$client" | _db_sql >/dev/null 2>&1 || { sayfail 'Account creation or grant failed; inspect account state.'; return 1; }
    sayok 'Scoped administrator created; TLS required.'
}
# fn: _db_service_state
    # Returns: Zero when systemd reports a loaded MySQL unit and its states.
    # Usage: _db_service_state
_db_service_state() {
    local properties='' property='' state_value='' loaded=''
    properties=$(systemctl show "$DB_SERVICE" --property=LoadState,ActiveState,SubState,UnitFileState) || {
        sayfail 'Cannot query MySQL service state.'; return 1;
    }
    DB_ACTIVE_STATE=unknown DB_SUB_STATE=unknown DB_STARTUP_STATE=unknown
    while IFS='=' read -r property state_value; do
        case "$property" in
            LoadState) loaded="$state_value" ;;
            ActiveState) DB_ACTIVE_STATE="$state_value" ;;
            SubState) DB_SUB_STATE="$state_value" ;;
            UnitFileState) DB_STARTUP_STATE="${state_value:-unknown}" ;;
        esac
    done <<< "$properties"
    [[ "$loaded" == loaded ]] || { sayfail "MySQL service is not loaded: ${loaded:-unknown}."; return 1; }
}
# fn: _db_service_step
    # Purpose:
    #   Execute one service operation and verify its actual postcondition.
    #
    # Arguments:
    #   $1: start, stop, enable or disable.
    #
    # Returns:
    #   Zero on verified success or dry run; nonzero otherwise.
    #
    # Usage:
    #   _db_service_step stop
_db_service_step() {
    local operation="$1" rc=0
    saystart "MySQL service: $operation"
    _db_run_write systemctl "$operation" "$DB_SERVICE" || rc=$?
    if (( rc != 0 )); then
        sayfail "systemctl $operation failed (exit $rc)."
        return "$rc"
    fi
    if (( ${FLAG_DRYRUN:-0} )); then return 0; fi
    _db_service_state || return 1
    sayinfo "Service status: $DB_ACTIVE_STATE ($DB_SUB_STATE); automatic startup: $DB_STARTUP_STATE"
    case "$operation" in
        start) [[ "$DB_ACTIVE_STATE" == active && "$DB_SUB_STATE" == running ]] ;;
        stop) [[ "$DB_ACTIVE_STATE" == inactive ]] ;;
        enable) [[ "$DB_STARTUP_STATE" == enabled ]] ;;
        disable) [[ "$DB_STARTUP_STATE" == disabled ]] ;;
        *) return 2 ;;
    esac || { sayfail "MySQL service $operation postcondition failed."; return 1; }
    sayok "MySQL service $operation verified."
    return 0
}
# fn: _db_service_summary
    # Returns: Rendering status for the current systemd snapshot.
    # Usage: _db_service_summary
_db_service_summary() {
    sgnd_print_labeledvalue --label 'Service status' --value "$DB_ACTIVE_STATE ($DB_SUB_STATE)" --pad 3
    sgnd_print_labeledvalue --label 'Automatic startup' --value "$DB_STARTUP_STATE" --pad 3
    sgnd_print_sectionheader --border "$LN_H"
    sgnd_print
}

# fn: _db_service_restart
    # Returns: First failed operation or the verified start result.
    # Usage: _db_service_restart
_db_service_restart() {
    _db_service_step stop || return $?
    if (( ! ${FLAG_DRYRUN:-0} )); then
        _db_service_summary
        sleep 1
    fi
    _db_service_step start
}

# fn: _db_service_start
    # Returns: Service operation status.
    # Usage: _db_service_start
_db_service_start() { _db_service_step start; }

# fn: _db_service_stop
    # Returns: Service operation status.
    # Usage: _db_service_stop
_db_service_stop() { _db_service_step stop; }

# fn: _db_service_enable
    # Returns: Service operation status.
    # Usage: _db_service_enable
_db_service_enable() { _db_service_step enable; }

# fn: _db_service_disable
    # Returns: Service operation status.
    # Usage: _db_service_disable
_db_service_disable() { _db_service_step disable; }

# fn: _db_service_menu
    # Returns: Framework menu rendering status.
    # Usage: _db_service_menu
_db_service_menu() {
    # Hide the executable build only while rendering this submenu.
    local SGND_SCRIPT_VERSION='' SGND_SCRIPT_BUILD=''
    sgnd_menu_show_menu || return $?
    sgnd_print --text 'Q) Back' --pad 3
    sgnd_print
    sgnd_print_sectionheader --border "$DL_H"
    printf '   %sOption%s : ' "$(sgnd_sgr "$SGND_UI_LABEL")" "$RESET" >/dev/tty
}

# fn: _db_service
    # Returns: Zero on Back, nonzero on status, rendering or input failure.
    # Usage: _db_service
_db_service() {
    local mysql_service_selection=''
    local DB_ACTIVE_STATE=unknown DB_SUB_STATE=unknown DB_STARTUP_STATE=unknown
    local SGND_MENU_SHOW_TOGGLEBAR=0 SGND_MENU_Q_EXIT=1
    local SGND_CURRENT_MODULE_SOURCE=manage-mysql SGND_MENU_ACTIVE_SOURCE=manage-mysql
    sgnd_menu_create 'MySQL Service Management' ' ' _db_service_summary || return $?
    sgnd_menu_register_group mysql-service '' '' 0 1 10 || return $?
    sgnd_menu_register_item mysql-start mysql-service 'Start service' _db_service_start '' 0 0 1 0 || return $?
    sgnd_menu_register_item mysql-stop mysql-service 'Stop service' _db_service_stop '' 0 0 1 0 || return $?
    sgnd_menu_register_item mysql-restart mysql-service 'Restart service' _db_service_restart '' 0 0 1 0 || return $?
    sgnd_menu_register_item mysql-enable mysql-service 'Enable automatic startup' _db_service_enable '' 0 0 1 0 || return $?
    sgnd_menu_register_item mysql-disable mysql-service 'Disable automatic startup' _db_service_disable '' 0 0 1 0 || return $?

    while true; do
        _db_service_state || return 1
        _db_service_menu || return $?
        sgnd_menu_read_choice mysql_service_selection || {
            sayfail 'Service menu input unavailable.'
            return 1
        }
        case "$mysql_service_selection" in
            EXIT|ESC|q|Q) mysql_cancelled=1; return 0 ;;
            RESET|REDRAW) continue ;;
            [1-5])
                if ! sgnd_menu_dispatch "$mysql_service_selection"; then
                    saywarning 'Service operation failed; refreshing actual state.'
                fi
                ;;
            *) saywarning 'Invalid service menu option.' ;;
        esac
        sleep 2
    done
}
# fn: _db_tools
    # Returns: Client installation status.
    # Usage: _db_tools
_db_tools() { _db_require_ubuntu && _db_run_write apt-get install -y --no-remove mysql-client; }
# fn: _db_logs
    # Returns: Journal inspection status.
    # Usage: _db_logs
_db_logs() { sudo journalctl -u "$DB_SERVICE" -n 80 --no-pager; }
# fn: _db_backup
    # Returns: Zero; guidance only.
    # Usage: _db_backup
_db_backup() { sayinfo 'Use mysqldump for logical backups; validate restores separately. No changes made.'; }

# - Action dispatch ----------------------------------------------------------------
    # fn: _run_action
        # Purpose:
        #   Execute management action and retain its exit status.
        #
        # Arguments:
        #   - `$1`: Management action to execute.
        # Usage:
        #   ```bash
        #   _run_action "status"
        #   ```
    _run_action() {
        local action="${1:?missing action}" rc=0 mysql_cancelled=0
        saystart "MySQL action: $action"
        sayinfo "Dry run: ${FLAG_DRYRUN:-0}"
        case "$action" in
            prepare) _db_prepare || rc=$? ;;
            repository) _db_repository || rc=$? ;;
            install) _db_prepare || rc=$? ;;
            configure) _db_configure || rc=$? ;;
            tools) _db_tools || rc=$? ;;
            storage) _db_storage || rc=$? ;;
            network) _db_network || rc=$? ;;
            memory) _db_memory || rc=$? ;;
            access) _db_access || rc=$? ;;
            service) _db_service || rc=$? ;;
            firewall) _db_firewall || rc=$? ;;
            validate) _db_validate || rc=$? ;;
            status) _db_status || rc=$? ;;
            logs) _db_logs || rc=$? ;;
            backup) _db_backup || rc=$? ;;
            *) sayfail "Unknown MySQL action: $action"; return 2 ;;
        esac
        if (( rc == 0 && mysql_cancelled )); then
            sayinfo "MySQL action $action cancelled or menu closed."
        elif (( rc != 0 )); then
            sayfail "MySQL action $action failed (exit $rc)."
        else
            sayend "MySQL action $action completed."
        fi
        return "$rc"
    }

# - Main ----------------------------------------------------------------------------
    # fn: main
        # Purpose:
        #   Dispatch command-line options to the appropriate management workflow.
        #
        # Usage:
        #   ```bash
        #   main "$@"
        #   ```
    main() {
        _framework_locator || return $?
        sgnd_exe_start "$@" || return $?
        _run_action "${ACTION:-status}"
    }
    main "$@"
