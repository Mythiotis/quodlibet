<script lang="ts">
  // Minerva, die Eule. mood: neutral | happy | sad | thinking | sleepy
  let { mood = "neutral", size = 96 }: { mood?: string; size?: number } = $props();
</script>

<svg
  class="owl {mood}"
  width={size}
  height={size}
  viewBox="0 0 512 512"
  role="img"
  aria-label="Eule Minerva"
>
  <ellipse cx="256" cy="300" rx="150" ry="160" fill="#B9A3E3" />
  <path d="M130 190 L150 92 L208 160 Z" fill="#B9A3E3" />
  <path d="M382 190 L362 92 L304 160 Z" fill="#B9A3E3" />
  <ellipse cx="256" cy="345" rx="92" ry="100" fill="#F3E9FF" />
  <path
    d="M220 330 q12 10 24 0 M268 330 q12 10 24 0 M244 370 q12 10 24 0"
    stroke="#D5C4F2" stroke-width="7" fill="none" stroke-linecap="round"
  />
  <circle cx="198" cy="232" r="56" fill="#FFFFFF" />
  <circle cx="314" cy="232" r="56" fill="#FFFFFF" />
  {#if mood === "happy"}
    <path d="M168 240 q30 -34 60 0" stroke="#3D3356" stroke-width="14" fill="none" stroke-linecap="round" />
    <path d="M284 240 q30 -34 60 0" stroke="#3D3356" stroke-width="14" fill="none" stroke-linecap="round" />
  {:else if mood === "sleepy"}
    <path d="M170 240 h56" stroke="#3D3356" stroke-width="14" stroke-linecap="round" />
    <path d="M286 240 h56" stroke="#3D3356" stroke-width="14" stroke-linecap="round" />
  {:else}
    <circle cx={mood === "thinking" ? 214 : 206} cy={mood === "thinking" ? 222 : 238} r="26" fill="#3D3356" />
    <circle cx={mood === "thinking" ? 322 : 306} cy={mood === "thinking" ? 222 : 238} r="26" fill="#3D3356" />
    <circle cx="215" cy="228" r="9" fill="#FFFFFF" />
    <circle cx="315" cy="228" r="9" fill="#FFFFFF" />
  {/if}
  {#if mood === "sad"}
    <path d="M150 178 l60 22" stroke="#3D3356" stroke-width="12" stroke-linecap="round" />
    <path d="M362 178 l-60 22" stroke="#3D3356" stroke-width="12" stroke-linecap="round" />
    <path d="M150 268 q-6 22 4 30" stroke="#A9D4FF" stroke-width="12" fill="none" stroke-linecap="round" />
  {/if}
  <path d="M238 272 L274 272 L256 300 Z" fill="#FFB86B" />
  <ellipse cx="160" cy="290" rx="20" ry="12" fill="#F7A8B8" opacity="0.8" />
  <ellipse cx="352" cy="290" rx="20" ry="12" fill="#F7A8B8" opacity="0.8" />
  <path d="M146 118 L256 72 L366 118 L256 164 Z" fill="#3D3356" />
  <rect x="216" y="128" width="80" height="30" rx="8" fill="#3D3356" />
  <path d="M352 124 L352 176" stroke="#FFB86B" stroke-width="7" stroke-linecap="round" />
  <circle cx="352" cy="182" r="10" fill="#FFB86B" />
</svg>

<style>
  .owl { display: block; margin: 0 auto; }
  .happy { animation: wobble 0.6s ease 2; }
  .sad { animation: shake 0.4s ease 1; }
</style>
