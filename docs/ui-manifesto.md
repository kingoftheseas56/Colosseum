# **Colosseum UI Manifesto**

## **1. The philosophy of space**

- Space is the defining characteristic of Colosseum's visual identity.
- Empty space is an intentional design element, not wasted screen real estate.
- Fewer things per screen, never less space per thing.
- Every element must have room to breathe.
- Wallpapers are part of the interface, not merely decorative backgrounds.
- Posters, thumbnails, widgets and controls should feel like they inhabit a space rather than occupy a grid.
- Visual hierarchy must be established through placement, scale, spacing and typography.
- Never increase content density at the expense of visual identity.
- Colosseum should feel closer to a personal media operating system than a conventional streaming application.
- This philosophy must survive across desktop, tablet, mobile and web, even when their layouts differ.

## **2. Visual identity**

- Colosseum must look like Colosseum, not Qt, Windows, Android or a generic web application.
- Default toolkit styling must never appear in the ordinary user-facing interface.
- Glass, transparency and depth should complement the wallpaper without compromising readability.
- Black, white and gray form the foundation of the interface, with deliberate use of established accent colors.
- Media artwork provides the majority of visual richness.
- Decorative effects must serve the composition rather than compete with it.
- Every world may have its own personality, but all worlds must belong to the same visual family.
- Tributes are intentional artistic exceptions to the standard visual language.

## **3. Components and controls**

- Reuse existing Colosseum components before creating new ones.
- Inspect neighboring controls before introducing a button, menu, dialog or input field.
- Maintain consistent padding, corner radii, borders, opacity and alignment.
- Buttons must reflect their importance through visual hierarchy.
- Secondary actions must not visually compete with primary actions.
- Avoid unnecessary containers, borders, dividers and nested cards.
- Do not introduce a new component when an existing component already serves the same purpose.
- Hover, pressed, selected, focused and disabled states must follow established house conventions.
- Native functionality does not justify native-looking controls.

## **4. Typography**

- Respect Colosseum's established typography, including Fraunces and Inter where appropriate.
- Typography must establish hierarchy without relying excessively on boldness or color.
- Page titles, section headings, metadata and controls must remain visually distinguishable.
- Never introduce arbitrary fonts or font sizes without justification.
- Text must remain legible against both static and animated wallpapers.
- Labels should be concise, natural and consistent throughout the application.

## **5. Iconography**

- Use established Lucide and SVG icons.
- Never use emojis or arbitrary Unicode characters as interface icons.
- Maintain consistent icon sizes, stroke weights and optical alignment.
- Icons must communicate recognizable actions.
- The same action must use the same icon across worlds.
- Do not introduce decorative icons where text alone is sufficient.

## **6. Artwork and media presentation**

- Artwork is a first-class element of Colosseum's identity.
- Preserve the intended aspect ratio of posters, covers and thumbnails.
- Never stretch, distort or unnecessarily crop artwork.
- Prefer authentic media artwork over fabricated substitutes.
- Interface chrome must support the artwork rather than overwhelm it.
- Loading and missing-artwork states must preserve the surrounding composition.
- Media collections should feel curated, not like database results.

## **7. Motion and interaction**

- Animation must communicate continuity, hierarchy or interaction.
- Transitions should feel natural and deliberate.
- Avoid excessive animation, unnecessary bouncing and distracting effects.
- Navigation should preserve the user's sense of spatial orientation.
- Interfaces must remain responsive during transitions.
- Motion must never obstruct functionality.

## **8. Cross-platform consistency**

- Adapt the composition to the device; do not abandon the design philosophy.
- Mobile interfaces must be designed for mobile rather than mechanically shrinking desktop layouts.
- Touch, mouse, keyboard and controller interactions must respect their respective input requirements.
- Platform-specific implementation differences must not dictate visual identity.
- QML and HTML implementations must follow the same product design principles.
- Accessibility and readability must not be sacrificed for aesthetics.

## **9. Implementation and acceptance**

- Functional correctness does not constitute visual acceptance.
- A successful build does not prove that an interface is well designed.
- Every new UI element must be evaluated within its surrounding interface.
- Existing accepted designs take precedence over an agent's generic aesthetic preferences.
- Never redesign an unrelated interface while implementing a functional change.
- Inspect existing components and visual conventions before writing new UI code.
- Visually verify changes in the running application whenever possible.
- Do not claim visual acceptance without visual evidence.
- Implementation convenience must never override established design direction.
- Every contributor and coding agent modifying Colosseum's interface must follow this manifesto.

**Space is not what remains after placing the interface. Space is what the interface is designed around.**