// Turbopack bundles each guide as plain Markdown for the Worker.
declare module "*.md" {
  const markdown: string;
  export default markdown;
}
