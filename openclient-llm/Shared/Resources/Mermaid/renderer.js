// Runs in WebKit's isolated client world. Never mount the SVG or bind its interactions.
mermaid.startOnLoad = false;

globalThis.renderDiagram = async (source, dark) => {
    mermaid.initialize({
        startOnLoad: false,
        securityLevel: "strict",
        theme: dark ? "dark" : "default",
        limits: {
            maxSourceLength: 16384, maxNodes: 100, maxEdges: 150,
            maxDepth: 20, maxLayoutWork: 200000, maxOutputLength: 1000000
        }
    });

    const { svg, width, height, diagramType } = await mermaid.render("diagram", source);
    if (diagramType === "error" || !svg.startsWith("<svg ") || svg.length > 1000000 ||
        !Number.isFinite(width) || !Number.isFinite(height) ||
        width <= 0 || height <= 0 || Math.max(width, height) > 16000) {
        return null;
    }

    // Load only as a self-contained image. An explicit viewport also keeps Safari from
    // rasterizing a percentage-sized SVG at the default 300 × 150 resolution.
    const scale = Math.min(3, 4096 / width, 4096 / height, Math.sqrt(4000000 / (width * height)));
    const w = Math.max(1, Math.floor(width * scale));
    const h = Math.max(1, Math.floor(height * scale));
    const sized = svg.replace(/^<svg [^>]+>/, tag => tag
        .replace(/ (width|height)="[^"]*"/g, "")
        .replace(/max-width:[^;"]+;?/, "")
        .replace("<svg ", `<svg width="${w}" height="${h}" `));
    const image = new Image();
    image.src = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(sized);
    await image.decode();

    const canvas = document.createElement("canvas");
    canvas.width = w;
    canvas.height = h;
    try {
        const context = canvas.getContext("2d");
        context.fillStyle = dark ? "#171717" : "#ffffff";
        context.fillRect(0, 0, w, h);
        context.drawImage(image, 0, 0, w, h);
        const png = canvas.toDataURL("image/png");
        return png.length <= 8000000 ? png.split(",")[1] : null;
    } finally {
        canvas.width = canvas.height = 0;
    }
};
