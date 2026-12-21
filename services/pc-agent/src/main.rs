mod executor;
mod policy;

use anyhow::Result;
use futures_util::{SinkExt, StreamExt};
use serde_json::json;
use std::env;
use std::time::Duration;
use tokio_tungstenite::{connect_async, tungstenite::Message};
use tracing::{error, info, warn};

use crate::executor::{collect_system_telemetry, execute_gated_command};
use crate::policy::CommandRequest;

#[tokio::main]
async fn main() -> Result<()> {
    tracing_subscriber::fmt()
        .with_env_filter("info")
        .init();

    let core_http = env::var("DIAN_CORE_URL").unwrap_or_else(|_| "http://127.0.0.1:8000".into());
    let core_ws = env::var("DIAN_CORE_WS_URL").unwrap_or_else(|_| "ws://127.0.0.1:8000/api/v1/ws".into());
    let access_token = env::var("DIAN_ACCESS_TOKEN").expect("DIAN_ACCESS_TOKEN must be set");
    let device_id = env::var("DIAN_DEVICE_ID").expect("DIAN_DEVICE_ID must be set");

    let telemetry = collect_system_telemetry();
    info!(host = %telemetry.host_name, os = %telemetry.os_version, "DIAN PC Agent starting");

    let http_client = reqwest::Client::new();
    let hb_url = format!("{}/api/v1/devices/{}/heartbeat", core_http.trim_end_matches('/'), device_id);
    let token_clone = access_token.clone();

    tokio::spawn(async move {
        let mut interval = tokio::time::interval(Duration::from_secs(30));
        loop {
            interval.tick().await;
            if let Err(err) = http_client
                .post(&hb_url)
                .bearer_auth(&token_clone)
                .send()
                .await
            {
                warn!(error = %err, "Heartbeat failed");
            }
        }
    });

    let ws_url = format!("{}?token={}", core_ws, access_token);
    let (ws_stream, _) = connect_async(&ws_url).await?;
    info!("Connected to DIAN AI Core WebSocket");

    let (mut write, mut read) = ws_stream.split();
    while let Some(msg) = read.next().await {
        match msg {
            Ok(Message::Text(txt)) => {
                if let Ok(val) = serde_json::from_str::<serde_json::Value>(&txt) {
                    if val.get("type").and_then(|t| t.as_str()) == Some("command") {
                        if let Ok(cmd) = serde_json::from_value::<CommandRequest>(val["payload"].clone()) {
                            let res = match execute_gated_command(&cmd) {
                                Ok(out) => json!({ "status": "ok", "output": out }),
                                Err(e) => json!({ "status": "error", "error": e.to_string() }),
                            };
                            let reply = json!({
                                "type": "command_result",
                                "id": val["id"],
                                "payload": res
                            });
                            let _ = write.send(Message::Text(reply.to_string())).await;
                        }
                    }
                }
            }
            Ok(Message::Close(_)) => break,
            Err(e) => {
                error!(error = %e, "WebSocket error");
                break;
            }
            _ => {}
        }
    }

    Ok(())
}
