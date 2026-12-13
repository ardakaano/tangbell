// Mandalina Zili OpenCode plugin v2.0.0
// Sadece 127.0.0.1:8779 adresine, oturum durumu gönderir. Prompt veya kod göndermez.
// OpenCode V2 plugin API'si: default export { id, setup(ctx) }.

const ENDPOINT = "http://127.0.0.1:8779/status";
const PLUGIN_VERSION = "2.0.0";
const TYPES = [
  "session.status",
  "session.idle",
  "session.execution.started",
  "session.execution.succeeded",
  "session.execution.failed",
  "permission.asked",
  "permission.replied",
  "session.deleted",
];

function projectName(directory) {
  const parts = String(directory ?? "").split("/").filter(Boolean);
  return parts.at(-1) ?? "OpenCode";
}

export default {
  id: "mandalina-zili",
  setup(ctx) {
    const controller = new AbortController();
    const known = new Set();
    const directories = new Map();
    let chain = Promise.resolve();
    const fallbackDirectory = ctx?.location?.directory ?? "";

    async function resolveSession(sessionID, hint) {
      let directory = directories.get(sessionID) || "";
      let title = "";
      try {
        const info = await ctx.session.get({ sessionID });
        const resolved = info?.location?.directory ?? "";
        if (resolved) {
          directory = resolved;
          directories.set(sessionID, resolved);
        }
        title = typeof info?.title === "string" ? info.title : "";
      } catch {
        // Oturum bilgisi okunamazsa olayın konumunu veya eklentinin konumunu kullan.
      }
      if (!directory) directory = fallbackDirectory || hint || "";
      return { directory, title };
    }

    const push = (sessionID, state, hint) => {
      // Zincir, isteklerin sırasını korur ama OpenCode'u asla bekletmez.
      chain = chain
        .then(async () => {
          const session = state === "closed"
            ? { directory: "", title: "" }
            : await resolveSession(sessionID, hint);
          const payload = {
            id: "oc:" + sessionID,
            project: projectName(session.directory || fallbackDirectory),
            title: session.title,
            state,
            path: session.directory || fallbackDirectory,
            plugin: PLUGIN_VERSION,
          };
          try {
            await fetch(ENDPOINT, {
              method: "POST",
              headers: { "Content-Type": "application/json" },
              body: JSON.stringify(payload),
              signal: AbortSignal.timeout(600),
            });
          } catch {
            // Uygulama kapalıysa sessizce yut. Durum bir sonraki olayda yeniden gönderilir.
          }
        })
        .catch(() => {});
    };

    void (async () => {
      try {
        for await (const event of ctx.event.subscribe({ signal: controller.signal, types: TYPES })) {
          const data = event?.data ?? {};
          const sessionID = data.sessionID;
          if (!sessionID) continue;

          let state;
          switch (event.type) {
            case "session.status": {
              const type = data.status?.type;
              if (type === "busy" || type === "retry") state = "busy";
              if (type === "idle" && known.has(sessionID)) state = "done";
              break;
            }
            case "session.execution.started":
              state = "busy";
              break;
            case "session.execution.succeeded":
              state = "done";
              break;
            case "session.execution.failed":
              state = "error";
              break;
            case "session.idle":
              if (known.has(sessionID)) state = "done";
              break;
            case "permission.asked":
              state = "wait";
              break;
            case "permission.replied":
              state = "busy";
              break;
            case "session.deleted":
              state = "closed";
              break;
          }
          if (!state) continue;
          if (state === "closed") {
            known.delete(sessionID);
            directories.delete(sessionID);
          } else {
            known.add(sessionID);
          }
          push(sessionID, state, event?.location?.directory);
        }
      } catch (error) {
        if (!controller.signal.aborted) console.error("[mandalina-zili]", error);
      }
    })();

    return () => controller.abort();
  },
};
