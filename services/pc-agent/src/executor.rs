use anyhow::{bail, Result};
use serde::Serialize;
use std::process::Command;
use sysinfo::System;

use crate::policy::{evaluate_local_policy, CommandRequest, ExecutionDecision};

#[derive(Debug, Serialize)]
pub struct SystemTelemetry {
    pub host_name: String,
    pub os_version: String,
    pub total_memory_mb: u64,
    pub used_memory_mb: u64,
    pub cpu_count: usize,
}

pub fn collect_system_telemetry() -> SystemTelemetry {
    let mut sys = System::new_all();
    sys.refresh_all();
    SystemTelemetry {
        host_name: System::host_name().unwrap_or_else(|| "unknown".into()),
        os_version: System::long_os_version().unwrap_or_else(|| "Windows".into()),
        total_memory_mb: sys.total_memory() / (1024 * 1024),
        used_memory_mb: sys.used_memory() / (1024 * 1024),
        cpu_count: sys.cpus().len(),
    }
}

pub fn execute_gated_command(req: &CommandRequest) -> Result<String> {
    match evaluate_local_policy(req) {
        ExecutionDecision::Deny => bail!("Command '{}' denied by PC Agent policy.", req.command),
        ExecutionDecision::RequireApproval => {
            bail!("Command '{}' requires explicit Core approval_id.", req.command)
        }
        ExecutionDecision::Allow => {}
    }

    if req.scope == "pc:system_info" {
        let telemetry = collect_system_telemetry();
        return Ok(serde_json::to_string_pretty(&telemetry)?);
    }

    let output = Command::new(&req.command).args(&req.args).output()?;
    let stdout = String::from_utf8_lossy(&output.stdout).to_string();
    let stderr = String::from_utf8_lossy(&output.stderr).to_string();
    if !output.status.success() {
        bail!("Process exited with {}: {}", output.status, stderr);
    }
    Ok(stdout)
}
