# ==================================================================================
# SolidGroundUX Management Console Modules - MySQL
# ----------------------------------------------------------------------------------
# Metadata:
#   Version     : 2.2
#   Build       : development-v0.4.2
#   Shortname   : MYSQL
#   Source      : 63-mysql.sh
#   Type        : module
#   Group       : Modules
#   Subgroup    : MySQL
#   Purpose     : Install, configure, manage, validate, and inspect MySQL
# Description:
#   Registers host-management actions. Database administration is out of scope.
#   Development preview; runtime validation pending.

# ==================================================================================
set -uo pipefail

# - Library guard ------------------------------------------------------------------
    [[ "${BASH_SOURCE[0]}" != "$0" ]] || exit 2
    [[ -z "${SGND_63_MYSQL_LOADED:-}" ]] || return 0
    SGND_63_MYSQL_LOADED=1

    if declare -F sgnd_module_init_metadata >/dev/null 2>&1 \
        && declare -F sgnd_header_buffer_load >/dev/null 2>&1; then
        sgnd_module_init_metadata "${BASH_SOURCE[0]}"
    fi
# - Module metadata ----------------------------------------------------------------
    SGND_MYSQL_MODULE_ID="mysql"
    SGND_MYSQL_MODULE_NAME="MySQL"
    SGND_MODULE_ID="$SGND_MYSQL_MODULE_ID"
    SGND_MODULE_NAME="$SGND_MYSQL_MODULE_NAME"

# - Management dispatch -------------------------------------------------------------
    # fn: _mysql_run_manage
        # Purpose:
        #   Run the requested MySQL management action through the standalone executable.
        #
        # Arguments:
        #   - `$1`: Management action to execute.
        # Usage:
        #   ```bash
        #   _mysql_run_manage "status"
        #   ```
    _mysql_run_manage() {
        local action="${1:?missing action}"
        _sgnd_run_module_script "manage-mysql.sh" --action "$action"
    }

    # Record verified child actions using the console tracker.
    # fn: _mysql_record_step
        # Purpose:
        #   Record a MySQL preparation step in the console action tracker.
        #
        # Usage:
        #   ```bash
        #   _mysql_record_step
        #   ```
    _mysql_record_step() {
        if declare -F sgnd_console_record_action_result >/dev/null 2>&1; then
            sgnd_console_record_action_result "mysql-$1" "$2" || true
        fi
    }
    # fn: mysql_prepare
        # Purpose:
        #   Start MySQL setup and record completed child actions only after a fresh
        #   installation is verified as running; reconfiguration does not mark all steps.
        #
        # Returns:
        #   - Installer status; nonzero when setup or post-install verification fails.
        #
        # Usage:
        #   ```bash
        #   mysql_prepare
        #   ```
    mysql_prepare() {
        local had_package=0 actual_datadir=''
        if dpkg-query -W -f='${Status}' mysql-server 2>/dev/null | grep -qx 'install ok installed'; then
            had_package=1
        fi

        _mysql_run_manage prepare || return $?
        # Back and No also return zero. Only a fresh installation can earn child marks.
        (( had_package == 0 && ${FLAG_DRYRUN:-0} == 0 )) || return 0
        if dpkg-query -W -f='${Status}' mysql-server 2>/dev/null | grep -qx 'install ok installed' \
            && systemctl is-active --quiet mysql.service && command -v mysql >/dev/null 2>&1; then
            actual_datadir="$(sudo -n mysql --no-defaults --protocol=socket --batch --skip-column-names \
                -e 'SELECT @@datadir' 2>/dev/null)" || actual_datadir=''
            if [[ "$actual_datadir" == /* ]]; then
                _mysql_record_step storage 0
                _mysql_record_step network 0
                _mysql_record_step memory 0
            fi
        fi
        return 0
    }
    # fn: mysql_repository
        # Purpose:
        #   Forward the `repository` action to the MySQL manager.
        #
        # Returns:
        #   The status returned by the delegated action.
        #
        # Usage:
        #   ```bash
        #   mysql_repository
        #   ```
    mysql_repository() { _mysql_run_manage repository; }
    # fn: mysql_install
        # Purpose:
        #   Forward the `install` action to the MySQL manager.
        #
        # Returns:
        #   The status returned by the delegated action.
        #
        # Usage:
        #   ```bash
        #   mysql_install
        #   ```
    mysql_install() { _mysql_run_manage install; }
    # fn: mysql_configure
        # Purpose:
        #   Forward the `configure` action to the MySQL manager.
        #
        # Returns:
        #   The status returned by the delegated action.
        #
        # Usage:
        #   ```bash
        #   mysql_configure
        #   ```
    mysql_configure() { _mysql_run_manage configure; }
    # fn: mysql_tools
        # Purpose:
        #   Forward the `tools` action to the MySQL manager.
        #
        # Returns:
        #   The status returned by the delegated action.
        #
        # Usage:
        #   ```bash
        #   mysql_tools
        #   ```
    mysql_tools() { _mysql_run_manage tools; }
    # fn: mysql_storage
        # Purpose:
        #   Forward the `storage` action to the MySQL manager.
        #
        # Returns:
        #   The status returned by the delegated action.
        #
        # Usage:
        #   ```bash
        #   mysql_storage
        #   ```
    mysql_storage() { _mysql_run_manage storage; }
    # fn: mysql_network
        # Purpose:
        #   Forward the `network` action to the MySQL manager.
        #
        # Returns:
        #   The status returned by the delegated action.
        #
        # Usage:
        #   ```bash
        #   mysql_network
        #   ```
    mysql_network() { _mysql_run_manage network; }
    # fn: mysql_memory
        # Purpose:
        #   Forward the `memory` action to the MySQL manager.
        #
        # Returns:
        #   The status returned by the delegated action.
        #
        # Usage:
        #   ```bash
        #   mysql_memory
        #   ```
    mysql_memory() { _mysql_run_manage memory; }
    # fn: mysql_access
        # Purpose:
        #   Forward the `access` action to the MySQL manager.
        #
        # Returns:
        #   The status returned by the delegated action.
        #
        # Usage:
        #   ```bash
        #   mysql_access
        #   ```
    mysql_access() { _mysql_run_manage access; }
    # fn: mysql_service
        # Purpose:
        #   Forward the `service` action to the MySQL manager.
        #
        # Returns:
        #   The status returned by the delegated action.
        #
        # Usage:
        #   ```bash
        #   mysql_service
        #   ```
    mysql_service() { _mysql_run_manage service; }
    # fn: mysql_firewall
        # Purpose:
        #   Forward the `firewall` action to the MySQL manager.
        #
        # Returns:
        #   The status returned by the delegated action.
        #
        # Usage:
        #   ```bash
        #   mysql_firewall
        #   ```
    mysql_firewall() { _mysql_run_manage firewall; }
    # fn: mysql_validate
        # Purpose:
        #   Forward the `validate` action to the MySQL manager.
        #
        # Returns:
        #   The status returned by the delegated action.
        #
        # Usage:
        #   ```bash
        #   mysql_validate
        #   ```
    mysql_validate() { _mysql_run_manage validate; }
    # fn: mysql_status
        # Purpose:
        #   Forward the `status` action to the MySQL manager.
        #
        # Returns:
        #   The status returned by the delegated action.
        #
        # Usage:
        #   ```bash
        #   mysql_status
        #   ```
    mysql_status() { _mysql_run_manage status; }
    # fn: mysql_logs
        # Purpose:
        #   Forward the `logs` action to the MySQL manager.
        #
        # Returns:
        #   The status returned by the delegated action.
        #
        # Usage:
        #   ```bash
        #   mysql_logs
        #   ```
    mysql_logs() { _mysql_run_manage logs; }
    # fn: mysql_backup
        # Purpose:
        #   Forward the `backup` action to the MySQL manager.
        #
        # Returns:
        #   The status returned by the delegated action.
        #
        # Usage:
        #   ```bash
        #   mysql_backup
        #   ```
    mysql_backup() { _mysql_run_manage backup; }

# - Module validation contract ------------------------------------------------------
    # 0=passed, 1=failed, 2=warning, 3=skipped/not applicable.
    # fn: validate_module_mysql
        # Purpose:
        #   Validate the MySQL module and record its status for the console.
        #
        # Returns:
        #   A console validation status (0=pass, 1=fail, 2=warning, 3=skipped).
        #
        # Usage:
        #   ```bash
        #   validate_module_mysql
        #   ```
    validate_module_mysql() {
        if ! dpkg-query -W -f='${Status}' mysql-server 2>/dev/null | grep -q '^install ok installed$'; then
            SGND_MODULE_VALIDATION_MESSAGE="MySQL is not installed on this host."
            return 3
        fi
        if mysql_validate; then
            SGND_MODULE_VALIDATION_MESSAGE="MySQL validation passed."
            return 0
        fi
        SGND_MODULE_VALIDATION_MESSAGE="MySQL validation reported failures."
        return 1
    }

# - Console registration ------------------------------------------------------------
    # Native groups keep installation, operations and administration distinct.
    sgnd_menu_register_group "mysql-installation" "Installation & Configuration" "Install and configure MySQL" 0 1 670
    sgnd_menu_register_group "mysql-server" "Server Management" "Operate and inspect MySQL" 0 1 680
    sgnd_menu_register_group "mysql-administration" "Administration" "Administrator access and data protection" 0 1 690
    sgnd_menu_register_item "mysql-prepare" "mysql-installation" "Prepare / Install MySQL" "mysql_prepare" "Prerequisites, configuration questions, review and installation" 0 30 1 0
    sgnd_menu_register_item "mysql-storage" "mysql-installation" "Configure Data Directory" "mysql_storage" "Inspect or migrate data to persistent mounted storage" 0 30 1 1
    sgnd_menu_register_item "mysql-network" "mysql-installation" "Configure Network" "mysql_network" "Configure MySQL TCP port and listening interface" 0 30 1 1
    sgnd_menu_register_item "mysql-memory" "mysql-installation" "Configure Memory" "mysql_memory" "Configure InnoDB buffer pool" 0 30 1 1
    sgnd_menu_register_item "mysql-status" "mysql-server" "Show Status & Configuration" "mysql_status" "Server state, storage and DBeaver connection information" 0 30 1 0
    sgnd_menu_register_item "mysql-service" "mysql-server" "Service Management" "mysql_service" "Manage MySQL service" 0 30 1 0
    sgnd_menu_register_item "mysql-logs" "mysql-server" "View Logs" "mysql_logs" "Inspect MySQL service journal" 0 30 1 0
    sgnd_menu_register_item "mysql-access" "mysql-administration" "Manage Administrator Credentials" "mysql_access" "Manage dedicated remote administrator and workstation access" 0 30 1 0
    sgnd_menu_register_item "mysql-backup" "mysql-administration" "Backup / Restore" "mysql_backup" "MySQL backup and restore guidance, not an automated restore" 0 30 1 0
    sayinfo "MySQL module registered with the console."
