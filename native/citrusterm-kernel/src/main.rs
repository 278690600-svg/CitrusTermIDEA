use std::io::{self, BufRead, Write};

use anyhow::{Context, Result};
use citrusterm_kernel_core::KernelService;

fn main() -> Result<()> {
    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut writer = io::BufWriter::new(stdout.lock());
    let mut service = KernelService::new();

    for line in stdin.lock().lines() {
        let line = line.context("failed to read request from stdin")?;
        if line.trim().is_empty() {
            continue;
        }

        let response = service.handle_json_line(&line);
        serde_json::to_writer(&mut writer, &response)?;
        writer.write_all(b"\n")?;
        writer.flush()?;
    }

    Ok(())
}
