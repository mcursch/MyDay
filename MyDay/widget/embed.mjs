import { readFileSync, writeFileSync, unlinkSync } from "node:fs";

const script = readFileSync("dist/widget.js", "utf8").replace(/<\/script/gi, "<\\/script");
const template = readFileSync("widget/widget.html", "utf8");
if (!template.includes("<!--WIDGET_SCRIPT-->")) throw new Error("Widget template marker missing");
writeFileSync("dist/widget.html", template.replace("<!--WIDGET_SCRIPT-->", `<script type="module">${script}</script>`));
unlinkSync("dist/widget.js");
console.log("Built self-contained MCP App widget");
