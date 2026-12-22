// Minimaler Hash-Router (GitHub Pages kennt keine SPA-Weiterleitungen).
// Routen: #/  #/login  #/join?code=…  #/new  #/duel/<id>  #/play/<id>  #/ranking  #/stats  #/profile  #/admin  #/practice

export type Route = { name: string; params: Record<string, string>; query: URLSearchParams };

function parse(hash: string): Route {
  const h = hash.replace(/^#/, "") || "/";
  const [path, qs = ""] = h.split("?");
  const parts = path.split("/").filter(Boolean);
  const query = new URLSearchParams(qs);
  if (parts.length === 0) return { name: "home", params: {}, query };
  if ((parts[0] === "duel" || parts[0] === "play") && parts[1]) {
    return { name: parts[0], params: { id: parts[1] }, query };
  }
  return { name: parts[0], params: {}, query };
}

export const router = $state({ route: parse(location.hash) });

window.addEventListener("hashchange", () => {
  router.route = parse(location.hash);
  window.scrollTo(0, 0);
});

export function go(path: string, replace = false) {
  const target = "#" + path;
  if (replace) {
    history.replaceState(null, "", target);
    router.route = parse(target);
  } else {
    location.hash = path;
  }
}
