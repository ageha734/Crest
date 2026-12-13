import { untrack } from "svelte";

import {
    AcknowledgeDownloads,
    type LibraryLayout,
    type SpaceState,
    type UtilityFilter,
    UtilityList,
    type UtilityListAnswer,
    UtilitySurface,
} from "@crest/contracts";
import { motion } from "@crest/design";

import { Presence } from "../animation/Presence";
import { Timed } from "../animation/Timed";
import { CoreAnswer } from "../core/CoreAnswer.svelte";
import { KeyboardKey } from "../core/KeyboardKey";
import type { Downloads } from "../Downloads.svelte";
import type { Session } from "../Session";
import type { CoreMenuPresenter } from "../shell/ContextMenu/CoreMenuPresenter";
import { LibraryTileView } from "./Library/LibraryTileView";
import { UtilityAnswerView } from "./UtilityAnswerView";
import type { UtilityPresentation } from "./UtilityPresentation.svelte";
import { UtilityRowView } from "./UtilityRowView";
import type { UtilityView } from "./UtilityView";

/**
 * One Space's Library in its sidebar page, matching the Mac's
 * `BrowserSidebarUtilityCoordinator`: it asks the core's `UtilityList` for the
 * window's open view, search and filter, waits out typing before it searches,
 * asks again each minute so the time sections move on, and acknowledges the
 * Space's downloads while Downloads shows them. It lays the list out in rows
 * or tiles, as the person chose for every window.
 */
export class UtilityListModel {
    // #region Static Variables

    private static readonly searchDebounceMs = 60;
    private static readonly clockRefreshMs = 60_000;

    // #endregion

    // #region Variables

    /** The components that draw the list's rows. */
    public readonly rows: UtilityRowView;

    /** The components that draw the list's rows as tiles. */
    public readonly tiles: LibraryTileView;
    private readonly session: Session;
    private readonly presentation: UtilityPresentation;
    private readonly space: SpaceState;
    private readonly menus: CoreMenuPresenter;
    /** Whether the list's Space is the one the window shows, not a page beside it that a swipe would bring in. */
    private readonly isShown: () => boolean;
    private readonly answers: UtilityAnswerView;
    private readonly answer: CoreAnswer<UtilityList>;
    /** The list this one opened as, which it keeps showing while it closes. */
    private readonly opened: UtilitySurface;
    private debouncedSearch = $state("");

    /**
     * The first unread download while a list that reads the Downloads list is
     * visible in the shown Space, the Library's every view among them, as the
     * Mac's `acknowledgeDownloads(ifPresented:)`, stable across progress
     * reports. The Libraries of the pages beside it, ready for a swipe, leave
     * their Spaces' downloads unread.
     */
    private readonly unacknowledged = $derived.by(() => {
        if (!this.isShown()) return null;
        const surface = this.presentation.surface;
        if (surface === null || (surface !== UtilitySurface.downloads && !surface.gathersLists)) return null;
        return (
            this.session.state.downloads.find(
                (download) => download.profileId === this.space.profileId && !download.isAcknowledged,
            )?.id ?? null
        );
    });

    /** The list shown. */
    public get surface(): UtilitySurface {
        return this.presentation.surface ?? this.opened;
    }

    /** What the list draws below its toolbar, once the core answered for the list shown. */
    public readonly body = $derived.by((): UtilityView | null => {
        const answer = this.currentAnswer;
        return answer !== null ? this.answers.of(answer) : null;
    });

    /** Whether the list lays its rows out as tiles, as the core keeps the person's choice. */
    public get layout(): LibraryLayout {
        return this.session.appearance.current.libraryLayout;
    }

    /** Whether the search heads the list, where the address bar stands over the page rather than in the sidebar. */
    public get showsSearch(): boolean {
        return this.session.appearance.current.addressBarPlacement.showsBarInPageCards;
    }

    /** The core's latest answer, while it is for the list shown, or else the one the list opened with. */
    private get currentAnswer(): UtilityListAnswer | null {
        const latest = this.answer.current;
        if (latest !== null && latest.surface === this.surface) return latest;
        return this.presentation.preparedFor(this.space.id, this.surface);
    }

    // #endregion

    // #region Constructors

    /**
     * The list of `space` for `presentation`'s open list, whose menus open on
     * the window's `menus`; `isShown` says whether `space` is the Space the
     * window shows.
     */
    public constructor(
        session: Session,
        presentation: UtilityPresentation,
        space: SpaceState,
        downloads: Downloads | null,
        menus: CoreMenuPresenter,
        isShown: () => boolean,
    ) {
        this.session = session;
        this.presentation = presentation;
        this.space = space;
        this.menus = menus;
        this.isShown = isShown;
        this.opened = presentation.surface ?? UtilitySurface.archive;
        this.rows = new UtilityRowView(session, space, downloads, menus);
        this.tiles = new LibraryTileView(session, space, downloads, menus);
        this.answers = new UtilityAnswerView(this);
        this.answer = new CoreAnswer(session, () => this.question());
        $effect(() => this.debounceSearch());
        $effect(() => this.tickClock());
        $effect(() => this.acknowledgeDownloads());
    }

    // #endregion

    // #region Actions - Presentation

    /** Fades one view out as another takes its place. */
    public fade(node: Element): ReturnType<typeof Presence.transition> {
        if (Timed.reducesMotion()) return { duration: 0 };
        return Presence.transition(node, { pose: { opacity: 0 }, timing: motion.floatingPane });
    }

    // #endregion

    // #region Actions - Dismissal

    /** A click on the list's own blank space, not on a row, puts the list away. */
    public dismissIfBlank(event: MouseEvent): void {
        if (event.target === event.currentTarget) this.presentation.dismiss();
    }

    /** Escape closes the list after its search has cleared and its filter menu is closed. */
    public dismissFromKey(event: KeyboardEvent): void {
        if (event.defaultPrevented || !KeyboardKey.escape.matches(event) || this.menus.showsMenu) return;
        event.preventDefault();
        event.stopPropagation();
        this.presentation.dismiss();
    }

    // #endregion

    // #region Actions - Asking

    /** What the core is asked for `spaceId`'s `surface`, showing what `filter` keeps and matching `searchText`, now. */
    public static question(
        session: Session,
        spaceId: string,
        surface: UtilitySurface,
        filter: UtilityFilter,
        searchText: string,
    ): UtilityList {
        const now = new Date();
        const localMidnight = new Date(now.getFullYear(), now.getMonth(), now.getDate());
        // The calendar's next day, which a daylight saving change makes 23 or 25 hours away.
        const nextLocalMidnight = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
        return UtilityList({
            workspaceId: session.workspaceId,
            spaceId,
            surface,
            filter,
            searchText,
            now,
            localMidnight,
            nextLocalMidnight,
            utcOffsetMinutes: -now.getTimezoneOffset(),
        });
    }

    private question(): UtilityList | null {
        const surface = this.presentation.surface;
        if (surface === null) return null;
        return UtilityListModel.question(
            this.session,
            this.space.id,
            surface,
            this.presentation.filter,
            this.debouncedSearch,
        );
    }

    private debounceSearch(): (() => void) | undefined {
        const text = this.presentation.searchText;
        if (text.length === 0) {
            this.debouncedSearch = text;
            return undefined;
        }
        const timer = setTimeout(() => {
            this.debouncedSearch = text;
        }, UtilityListModel.searchDebounceMs);
        return () => clearTimeout(timer);
    }

    private tickClock(): () => void {
        const timer = setInterval(() => {
            this.answer.refresh();
        }, UtilityListModel.clockRefreshMs);
        return () => clearInterval(timer);
    }

    private acknowledgeDownloads(): void {
        if (!this.unacknowledged) return;
        // A refused acknowledgement changes nothing: the downloads moved on meanwhile.
        untrack(() =>
            this.session.core.send(AcknowledgeDownloads({ profileId: this.space.profileId })).catch(() => {}),
        );
    }

    // #endregion
}
