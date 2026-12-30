# DM6 Elm

## Version History

**0.6** -- Dec 30, 2026

* Multi-device **synchronization**, multi-user **collaboration**, both asynchronous and realtime
* Utilizes [@gampleman](https://github.com/gampleman)'s wonderful `elm-crdt` library. A CRDT (Conflict-free Replicated Data Type) is a data structure for distributed systems that lets multiple devices edit data independently — even offline — and automatically merge back without creating merge conflicts.
    * The entirety of a DM6 Elm "home map" along with all its nested content, including images, is now called a *document* and is addressed by the means of a *Document URL*
    * Opening a document URL on another device will connect the devices so that subsequent edits will be synced between them. This works for any number of devices.
    * Sharing a document URL with other person(s) allow working on that document collaboratively.
    * **No user accounts required**. A document URL acts as a secret. A user grants access to a document by sharing the URL e.g. via mail or messenger. A document URL is not guessable and never visually exposed by the browser.
    * **Multi-document** support. By creating individual documents and deliberately share (or don't share) their URLs the user effectively creates **access realms** (e.g. private, group A, group B).
    * Every user's browser remembers which documents are known to her, and she can switch between them quickly.
* Available document commands:
    * New document
    * Rename document
    * Switch between documents
    * Share (copies document URL to clipboard)
    * Delete document
    * Export document as a zip file, consisting of both full content (JSON) and all its image files. As a backup or to import into another installation.
    * Import a zip file (as created by export)
* A custom **relay server** manages document synchronization
    * DM6 Elm is fully functional when offline. **No internet connection required**. Your documents are editable offline. If the internet comes back the relay server sends 1) your document edits to your collaborator(s), and 2) merges their changes with your documents.
    * The relay server is a <200 lines server-side Node.js application, located in the repo's `server` directory.
* **No installation required**. Launch DM6 Elm directly from https://app.dmx.berlin, then internet can be dropped.

**0.5** -- Jul 24, 2026

* Major refactoring towards a **compile-time plugin architecture**
    * Plugins can provide additional box renderers (besides the default `TopicMap` renderer)
    * New renderer included: `TopicList`
        * Hierarchical topic lists
        * Both, topic order and nesting structure are adjustable by drag'n'drop
        * Existing toolbar commands are applicable (Create, Edit, Remove, Delete, Fullscreen, ...)
        * Cross-renderer drag'n'drop (move topics and/or entire sub-trees between maps and lists)
    * The box toolbar features a new command to switch between renderers
    * A box renderer comprises all aspects:
        * View model (additional data facets at both levels, per-topic and per-box)
        * Rendering
        * Hit-testing
        * Drag'n'drop
        * Auto-sizing
        * Messaging
* The strict "Topic" vs. "Box" distinction (as introduced in 0.3) is removed
    * Again there is a single *Create* button
    * A topic automatically turns into a box when dropping other topics onto it
    * Topics can be viewed fullscreen (work in progress)
* The "Unbox" command is removed (it will be replaced by a dedicated "TopicTree" renderer later on)
* Box's topic count includes nested boxes (recursively)
* Fixes:
    * Drag is aborted when pointer leaves window (no sticky topics)
    * Move-topic-to-box gesture creates a single undo step
* "About" info is moved to burger menu

**0.4.1** -- Mar 30, 2026

* Fix:
    * Store topic position when dragged within nested box

**0.4** -- Mar 25, 2026

* Basic mobile/touch support (uses pointer events instead mouse events)
* Select associations
    * Toolbar operations: Remove, Delete
* Import/Export based on Zip-file
    * Images are included
* Setting menu
    * Switch line styles ("cornered"/"straight")
    * Import/Export (moved from global toolbar)
* Created things and search results are revealed in selected whitebox, if any
* Created topics/boxes get default icons
* Fix:
    * Prohibit dropping box into box if cycle would be created

**0.3.1** -- Dec 25, 2025

* Fix:
    * Search/Traversal result's "Fullscreen" buttons don't create cycle
* Improvement:
    * Disable Fullscreen button if box is displayed fullscreen already
* Dev/build system based on Vite

**0.3** -- Dec 24, 2025

* Markdown
    * Topic content is rendered as Markdown
    * Text edit mode has individual toolbar
    * Insert images from local filesystem (file picker)
    * Images are stored (blobs) in browser's Indexed DB
* Router
    * URLs for addressing fullscreen maps
    * Browser back/forward buttons for history navigation
* UI controls/toolbars (replacing 0.2's prototypical controls)
    * Toolbars
        * Global tools
        * Map tools
        * Topic tools (including Box tools)
        * Text editor tools
    * Expand/collapse control
        * Switches display modes (for both, topics and boxes)
    * "Home" button goes to home map
* Search/Traversal results show "Fullscreen" button for boxes, to go to that box
    * Search result is revealed in selected box, if any (otherwise in fullscreen map)
    * Results are displayed along their icons
* Support for maps larger than window
    * The fullscreen map scrolls independently from app header
    * The map scroll values are persistent, restored when map is revisited
    * Create/reveal topic position respects map scroll values
    * Fix: associations (SVG) render properly on large maps
* Changes / Wording
    * Differentiate "Topic" and "Box" explicitly
        * Only boxes can be drop targets
        * Only boxes can be displayed 'fullscreen'
    * "Container" (for boxes) is obsolete
    * "Hide" is obsolete, now called "Remove"
    * "Map" describes the rendering of a box content (both, fullscreen or nested)
* Still runs as standalone HTML file, no web server needed

**0.2** -- Nov 7, 2025

* Features:
    * Search / Traverse
        * Search topics by text input
        * Traverse alongside associations
        * In both cases: preview result as "limbo" items on hover
    * Hide topics/associations
    * Undo/Redo
    * Import/Export JSON
* Improvements:
    * Internal *pinned* state to support stability in conjunction with un/boxing
* Fixes:
    * Drag topic in double revealed nested map
    * Draw association in double revealed nested map
    * Drop container on container
    * Auto-size container on delete-topic
    * Toolbar radio buttons don't fire twice
* Code/Build:
    * Modularization: feature modules with state and messages
    * `build-dev`/`build-prod` scripts (swap logger)

**0.1** -- Aug 6, 2025

* Features:
    * Map display (DOM/SVG)
        * Create topics, draw associations
        * Edit topics, plain text
        * Icon menu (for topic decoration)
        * Delete topics
    * Nested maps
        * Add topics to container
        * 2 Monad Display modes: *Label Only*, *Detail*
        * 3 Container Display modes: *Black Box*, *White Box*, *Unboxed*
        * Map auto-sizing
    * Fullscreen
        * For both, monads and containers
        * Back-navigation (multi-step)
    * `localStorage` persistence

Project begin -- Jun 11, 2025

---
Jörg Richter  
Dec 30, 2026
