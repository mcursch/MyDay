import { readFileSync, writeFileSync, unlinkSync } from "node:fs";

const script = readFileSync("dist/widget.js", "utf8").replace(/<\/script/gi, "<\\/script");
const template = readFileSync("widget/widget.html", "utf8");
if (!template.includes("<!--WIDGET_SCRIPT-->")) throw new Error("Widget template marker missing");
// A replacer function, because a plain string would expand "$&" and "$`" inside the script and break it.
const html = template.replace("<!--WIDGET_SCRIPT-->", () => `<script type="module">${script}</script>`);
if (!html.includes(script)) throw new Error("Widget script was altered while embedding");
writeFileSync("dist/widget.html", html);
unlinkSync("dist/widget.js");
console.log("Built self-contained MCP App widget");
