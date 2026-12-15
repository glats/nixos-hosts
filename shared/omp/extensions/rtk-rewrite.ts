export default function rtkRewriteExtension(pi: any): void {
  if (!Bun.which("rtk")) return;

  pi.on("tool_call", (event: any) => {
    if (event?.toolName !== "bash") return;
    const command = event?.input?.command;
    if (typeof command !== "string" || command.length === 0) return;

    const result = Bun.spawnSync(["rtk", "rewrite", command], {
      stdout: "pipe",
      stderr: "pipe",
    });
    if (result.exitCode !== 0 && result.exitCode !== 3) return;

    const rewritten = new TextDecoder().decode(result.stdout).trim();
    if (!rewritten || rewritten === command) return;

    return {
      input: {
        ...event.input,
        command: rewritten,
      },
    };
  });
}
