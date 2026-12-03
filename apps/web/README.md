# FlyNest web

Use Node.js 22. Run `npm ci`, `npm run lint`, `npm test`, `npm run build`, or `npm run dev`. Build variables and the local nginx API proxy setting are in `.env.example`. Docker Compose serves the UI and public API on port 8080. Tokens live in sessionStorage and memory.

## Frontend conventions

Use descriptive names, small components and straightforward control flow. When a rule is complex, express it in simple steps using familiar React and TypeScript patterns. The shared controls live in `src/components/ui/` and the design tokens in `tailwind.config.js`.

## Search hero image

The locally bundled image in `public/images/bengal-delta.webp` was generated with the built-in image generator. It illustrates the Bengal delta from an aircraft.

<details>
<summary>Image prompt</summary>

Wide editorial travel photograph for a premium Bangladesh domestic airline website. A white passenger jet wing stretches in from the far right edge above a winding blue-green river estuary and patchwork green islands of the Bengal delta, pools of soft afternoon light and subtle haze, blue sky along the upper quarter. The left third is calm distant atmosphere and water to support an overlapping headline. The most distinctive river channels and wing are centered on the right. Landscape panoramic crop, realistic, refined natural color, no lettering, no brand marks, no cabin window frame.

</details>
