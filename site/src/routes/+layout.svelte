<script lang="ts">
  import "../app.css";
  import { jsonLd } from "#lib/site.ts";

  let { children } = $props();

  // split so the string can't close this script block
  const jsonLdScript = `<script type="application/ld+json">${JSON.stringify(jsonLd)}</${"script"}>`;
</script>

<svelte:head> {@html jsonLdScript} </svelte:head>

<div
  class="min-h-screen bg-zinc-50 text-zinc-800 dark:bg-zinc-900 dark:text-zinc-200"
>
  {@render children()}
</div>
