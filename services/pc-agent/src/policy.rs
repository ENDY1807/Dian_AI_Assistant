use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum ExecutionDecision {
    Allow,
    RequireApproval,
    Deny,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CommandRequest {
    pub scope: String,
    pub command: String,
    pub args: Vec<String>,
    pub approval_id: Option<String>,
}

/// Explicitly blocked dangerous executables/patterns to prevent unrestricted shell execution.
const BLOCKED_BINARIES: &[&str] = &[
    "format",
    "diskpart",
    "bcdedit",
    "reg",
    "regedit",
    "cipher",
    "takeown",
    "icacls",
];

const SAFE_READONLY_COMMANDS: &[&str] = &["whoami", "hostname", "ipconfig", "systeminfo"];

pub fn evaluate_local_policy(req: &CommandRequest) -> ExecutionDecision {
    let bin = req.command.to_lowercase();
    if BLOCKED_BINARIES.iter().any(|b| bin == *b || bin.ends_with(&format!("\\{b}.exe"))) {
        return ExecutionDecision::Deny;
    }

    match req.scope.as_str() {
        "pc:system_info" | "pc:window_list" => ExecutionDecision::Allow,
        "pc:command_exec" => {
            if SAFE_READONLY_COMMANDS.contains(&bin.as_str()) {
                ExecutionDecision::Allow
            } else if req.approval_id.is_some() {
                ExecutionDecision::Allow
            } else {
                ExecutionDecision::RequireApproval
            }
        }
        "pc:app_launch" | "pc:app_close" | "pc:screenshot" => {
            if req.approval_id.is_some() {
                ExecutionDecision::Allow
            } else {
                ExecutionDecision::RequireApproval
            }
        }
        _ => ExecutionDecision::Deny,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn blocks_destructive_binaries() {
        let req = CommandRequest {
            scope: "pc:command_exec".into(),
            command: "diskpart".into(),
            args: vec![],
            approval_id: Some("appr_123".into()),
        };
        assert_eq!(evaluate_local_policy(&req), ExecutionDecision::Deny);
    }

    #[test]
    fn requires_approval_for_unapproved_exec() {
        let req = CommandRequest {
            scope: "pc:app_launch".into(),
            command: "notepad.exe".into(),
            args: vec![],
            approval_id: None,
        };
        assert_eq!(evaluate_local_policy(&req), ExecutionDecision::RequireApproval);
    }
}
