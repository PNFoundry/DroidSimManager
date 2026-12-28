# PN DroidSim Manager 0.5.4 · Installation on Neo

**English** · [Русский](../ru/BETA_0.5.4.md) · [Contents](README.md) · [Project home](../../README.md) <!-- docs-nav -->

Test a separate environment on the same Mac under the same account while preserving existing tools. Leave working packages in Finder alone. Use the synthetic Counter from the previous kit. Stop sessions, finish inspection and revoke MCP. Run one Manager version at a time.

<!-- section: evidence-from-the-primary-mac -->
## Evidence from the primary Mac

The extended suite passed 67 tests and skipped one hardware test. Counter ran on real apksim before removal and after restoring disposable copies of three packages. Checks covered paths, instance preservation and file substitution. Installation and reinstallation through the Manager model used simulated commands without Google network access. MCP tests passed with synthetic APKs. Network installation in a new Neo environment still needed verification at this point.

<!-- section: main-scenario -->
## Main scenario

1. Open Dependencies → Find components. Record the paths for Android CLI, apksim, ADB and aapt2. All system packages should be protected, including manual installations and those from 0.5.3 or earlier.
2. Create and confirm a separate environment. CLI may download its files. Check the environment title. The CLI launcher remains shared. On first creation apksim, ADB and aapt2 should be absent, even when installed elsewhere.
3. Try Counter. Missing apksim should lead to component setup without falling back to the system engine.
4. Choose Install missing components. Review the commands before confirming. Look for Manager installation badges, dates and sizes on all three new packages. Open Counter, increment and close it.
5. Restart the Manager and verify environment selection. Open Dependencies → Maintenance and review paths for Manager package removal. After confirmation, package directories move to backup storage. Guest data and original APKs should stay in place.
6. Retry without an engine. Reinstall missing packages. Launch the same Counter instance and check its saved value. Close it.
7. Restoring a backup to an occupied path should fail. Remove one current package via its menu, restore the previous copy and rescan. Surplus backups can be moved to Trash separately.
8. Return to the system environment and compare original paths. Launch should use the previous Android data. Switching back should recover the test installation.

<!-- section: interpreting-results -->
## Interpreting results

- The Manager environment is the default target for SDK and apksim. Install Homebrew separately if required and prepare the shared CLI launcher first. The Manager cannot remove these or system components.
- The private directory under `~/.pn-droidsim-…` contains CLI files, SDK, guest data and backups. It provides no VM isolation. Use trusted test APKs only. Catalog and history are shared.
- Dates refer to verified Manager installation records. Missing records or package substitution disable removal. Manual installations remain protected.
- Available SDK versions are queried on request. Normal checks are local. Review download failures, disk space and terms before retrying. Leave unfamiliar files untouched.
- Report step, version and redacted message. Use no banking apps, personal accounts or real documents.
