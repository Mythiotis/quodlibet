<script lang="ts">
  let { emoji, color, size = 44 }: { emoji: string; color: string; size?: number } = $props();
</script>

<span class="avatar" style="--c:{color}; --s:{size}px">{emoji}</span>

<style>
  .avatar {
    display: inline-grid;
    place-items: center;
    width: var(--s);
    height: var(--s);
    min-width: var(--s);
    border-radius: 50%;
    background: var(--c);
    font-size: calc(var(--s) * 0.55);
    line-height: 1;
    box-shadow: inset 0 -3px 0 rgba(0, 0, 0, 0.06);
  }
</style>
