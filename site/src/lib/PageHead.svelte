<script lang="ts">
  import { appName } from "./app.ts";
  import { ogImage, type PageMeta, pageUrl } from "./site.ts";

  let { meta }: { meta: PageMeta } = $props();

  const url = $derived(pageUrl(meta.path));
</script>

<svelte:head>
  <title>{meta.title}</title>
  <meta name="description" content={meta.description}>
  <link rel="canonical" href={url}>
  <meta property="og:type" content="website">
  <meta property="og:url" content={url}>
  <meta property="og:site_name" content={appName}>
  <meta property="og:title" content={meta.title}>
  <meta property="og:description" content={meta.description}>
  <meta property="og:image" content={ogImage.url}>
  <meta property="og:image:width" content={String(ogImage.width)}>
  <meta property="og:image:height" content={String(ogImage.height)}>
  <meta property="og:image:alt" content={ogImage.alt}>
  <meta property="og:locale" content="en_US">
  <meta name="twitter:card" content="summary_large_image">
  <meta name="twitter:title" content={meta.title}>
  <meta name="twitter:description" content={meta.description}>
  <meta name="twitter:image" content={ogImage.url}>
</svelte:head>
