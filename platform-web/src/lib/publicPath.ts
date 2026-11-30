// Mirrors shared/…/Product.kt (decisions D2): public pages live at /i/<institution-slug>/<page>.
export const SLUG = /^[a-z0-9-]{3,40}$/;

export function isValidSlug(slug: string): boolean {
  return SLUG.test(slug);
}

export function publicPath(slug: string, page = ''): string {
  if (!isValidSlug(slug)) throw new Error(`invalid institution slug: ${slug}`);
  const clean = page.replace(/^\/+/, '');
  return clean ? `/i/${slug}/${clean}` : `/i/${slug}`;
}
