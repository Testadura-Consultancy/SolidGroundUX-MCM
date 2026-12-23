# SolidGroundUX roadmap

**Draft · 23 December 2026**

SolidGround IV development has priority. The existing Windows Oracle VM can support Oracle provider work while the Linux module is deferred.

## 1. Align the SolidGroundUX console with SolidGround IV

Operators may run both consoles on the same machine. Match the SolidGround IV console’s layout and interaction patterns while keeping the active product easy to identify.

- [ ] Compare equivalent screens side by side. Align menu numbering, spacing, navigation keys, prompts, status labels and confirmation screens.
- [ ] Show **SolidGroundUX** or **SolidGround IV** in a consistent position in the header, separate from the current task or custom title. Keep the product name visible in submenus and at confirmation prompts, even with colour disabled.

- [ ] Discover the current state and report missing prerequisites before asking for input.
- [ ] Collect the answers needed to complete one block of work. Use current values as defaults and ask follow-up questions only when relevant.
- [ ] Present the proposed changes together. Offer Apply, Modify and Cancel, retaining answers when the user chooses Modify.
- [ ] Verify the result of each subtask. Report what succeeded, what failed and what remains outstanding.
- [ ] Treat Back and Cancel as normal navigation. Resolve how the console can preserve the previous completion indicator when an action is cancelled.
- [ ] Use the standard SGND menu, input and reporting facilities consistently across modules.

Review any proposed framework changes separately. Keep product-specific behaviour in the modules.

**Acceptance test** — Open both consoles on the same host with the same theme and colour disabled. Switch between them midway through a task. On each screen, verify that the operator can identify the product and current task before confirming or cancelling.

## 2. Make `sgnd` the SolidGroundUX command-line Integrator

Use `sgnd` as the common entry point for installed utilities. The interactive Management Console would be one of the commands it can launch.

| Proposed command | Purpose |
| --- | --- |
| `sgnd --help` | List commands available on this installation. |
| `sgnd deploy-workspace <args>` | Run the SDK workspace deployment utility. |
| `sgnd prepare-release <args>` | Run the SDK release preparation utility. |
| `sgnd manage-mysql <args>` | Run the MySQL management utility. |
| `sgnd console` | Open the SolidGroundUX Management Console. |

- [ ] Agree how the SDK, Management Console Modules and third parties can register commands. Keep the dispatcher independent of individual products and define how to handle duplicate names.
- [ ] Reuse the existing shell scripts. Pass arguments through unchanged, preserve exit codes and allow Bash to run readable scripts without the executable bit.
- [ ] Preserve the current `sgnd` preference commands and no-argument behaviour. Keep existing `sgnd-*` wrappers working for scripts and automation during migration.
- [ ] Review the proposed framework changes and obtain approval before implementation.

**Acceptance test** — Install and remove a command provider. Verify that `sgnd --help` and command availability follow the installation without editing the dispatcher. Compare arguments, output and exit status with the existing wrapper.

## 3. Support multiple Linux distributions

Keep Ubuntu as the baseline. **Red Hat Enterprise Linux (RHEL) is the first additional target.** The longer-term goal is to support other distributions without changing the user-facing workflow.

| Family | Distributions in scope for evaluation | Package tooling |
| --- | --- | --- |
| Debian | Ubuntu (baseline), Debian | APT / dpkg |
| Red Hat | RHEL (first expansion), Rocky Linux, AlmaLinux, Oracle Linux | DNF / RPM |
| SUSE | SUSE Linux Enterprise Server, openSUSE | Zypper / RPM |

- [ ] Inventory Ubuntu-specific assumptions in the framework, installer and management modules.
- [ ] Select the first RHEL release and architecture. Identify differences in repositories, packages, services, filesystem paths, firewall management and security policies.
- [ ] Run the same workflows on clean Ubuntu and RHEL VMs. Check installation, cancellation, failure reporting, reboot persistence and repeat execution.
- [ ] Publish a support matrix by distribution, release and module. Verify each combination independently before claiming support.

## 4. Add native Oracle database management

**Deferred until the RHEL foundation is ready.** Confirm Oracle support for the selected RHEL release and database edition before implementing `64-oracle` and `manage-oracle`.

- [ ] Support unattended native installation with separate software and data locations. Verify where Oracle actually stores its files.
- [ ] Discover Oracle Home, version, database and listener. Verify listener binding, firewall scope and database service registration independently.
- [ ] Verify that `FREE` is running and `FREEPDB1` is open read/write and registered with the listener. Report the client connection details without exposing credentials.
- [ ] Manage service lifecycle and automatic startup. Retest after reboot and repeat configuration without unnecessary changes.
- [ ] Agree the boundary between SolidGroundUX server management and SolidGround IV application schema provisioning.

**Acceptance test** — From a separate workstation, authenticate to `FREEPDB1` and execute SQL without manual server changes. Repeat after reboot.
