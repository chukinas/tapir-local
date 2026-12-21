defmodule TapirWeb.EditComponents do
  @moduledoc """
  What floats over the board while a bid is edited: the details of the
  selected task, its buttons, the selected link, the link bar and the tag
  picker. `TapirWeb.BidLive` handles their events.
  """
  use TapirWeb, :html

  alias Tapir.Board.{Document, Edits, TunnelVision}

  ## Searching the board

  attr :search, :string, required: true
  attr :hits, :list, required: true
  attr :at, :any, required: true, doc: "the hit last stepped to, as `{index, id}`"
  attr :hidden, :boolean, required: true

  def search_card(assigns) do
    ~H"""
    <div
      id="search-card"
      role="search"
      class={[
        "absolute top-0 left-4 z-20 w-[min(380px,calc(100%-2rem))] items-center gap-1 rounded-b-box bg-info p-2 text-white shadow-xl",
        if(@hidden, do: "hidden", else: "flex")
      ]}
    >
      <form id="board-search" phx-change="search_board" class="min-w-0 grow">
        <label class={[
          "input input-sm w-full text-base-content",
          @search != "" && "border-signal outline-signal"
        ]}>
          <input
            id="search-query"
            name="search"
            type="text"
            value={@search}
            placeholder="Search names and notes"
            aria-label="Search names and notes"
            autocomplete="off"
            phx-hook="SearchBox"
            phx-debounce="100"
            phx-mounted={JS.focus()}
          />
          <span
            id="search-count"
            role="status"
            class={["whitespace-nowrap", if(@hits == [], do: "text-error", else: "text-ink-soft")]}
          >
            {count_hits(@search, @hits, @at)}
          </span>
        </label>
      </form>
      <.card_button
        id="previous-hit"
        phx-click={step_search(-1)}
        disabled={@hits == []}
        aria-label="Previous match"
        title="Previous match (Shift+Enter)"
      >
        <.icon name="hero-chevron-up" class="size-4" />
      </.card_button>
      <.card_button
        id="next-hit"
        phx-click={step_search(1)}
        disabled={@hits == []}
        aria-label="Next match"
        title="Next match (Enter)"
      >
        <.icon name="hero-chevron-down" class="size-4" />
      </.card_button>
      <.card_button
        id="close-search"
        phx-click="close_search"
        aria-label="Close search"
        title="Close search (Esc)"
      >
        <.icon name="hero-x-mark" class="size-4" />
      </.card_button>
    </div>
    """
  end

  # The cursor stays in the search box, so its keys still work.
  defp step_search(direction) do
    "step_search" |> JS.push(value: %{direction: direction}) |> JS.focus(to: "#search-query")
  end

  defp count_hits(search, hits, at) do
    cond do
      String.trim(search) == "" ->
        ""

      hits == [] ->
        "none"

      index = at && Enum.find_index(hits, &(&1 == elem(at, 1))) ->
        "#{index + 1} of #{length(hits)}"

      true ->
        "#{length(hits)} found"
    end
  end

  ## The details of a task

  attr :document, :map, required: true
  attr :task, :map, required: true
  attr :standing, :map, required: true, doc: "whether it is done or cleared"
  attr :drawn, :any, required: true, doc: "the uuids on the board"
  attr :fresh, :boolean, required: true, doc: "just added, its name still to be typed"
  attr :show_details, :boolean, required: true
  attr :width_resets, :integer, required: true, doc: "how many widths have been refused"

  def details_panel(assigns) do
    members = Edits.members(assigns.document, assigns.task.uuid)
    box = assigns.task.group && Edits.task(assigns.document, assigns.task.group)
    here = assigns.task.uuid in assigns.drawn
    snooze_until = assigns.task.snooze_until || (box && box.snooze_until)

    assigns =
      assign(assigns, members: members, box: box, here: here, snooze_until: snooze_until)

    ~H"""
    <aside
      id="details"
      data-side-panel
      aria-label="Task details"
      class="absolute inset-y-0 right-0 z-10 flex w-[min(400px,100%)] flex-col gap-4 overflow-y-auto border-l border-base-300 bg-base-100 p-4 shadow-xl"
    >
      <div class="flex items-start gap-3">
        <button
          id="details-done"
          type="button"
          role="checkbox"
          class="checkbox mt-1.5"
          aria-checked={to_string(@standing.done or @standing.cleared)}
          aria-label="Complete"
          title={done_title(@task, @standing, @members)}
          disabled={@task.gate or @standing.done_by_members}
          phx-click="set_done"
          phx-value-uuid={@task.uuid}
          phx-value-done={to_string(!@standing.done)}
          phx-value-keep="true"
        />
        <.text_box
          id={"description-" <> @task.uuid}
          uuid={@task.uuid}
          field="description"
          value={@task.description}
          label="Description"
          fresh={@fresh}
          next={"notes-" <> @task.uuid}
          class="min-h-0 textarea-ghost px-2 py-1 text-lg leading-snug font-semibold"
        />
        <button
          id="close-details"
          type="button"
          class="btn btn-circle btn-ghost btn-sm"
          phx-click="deselect"
          aria-label="Close details"
        >
          <.icon name="hero-x-mark" class="size-4" />
        </button>
      </div>

      <div
        :if={!@here}
        id="not-drawn"
        class="flex items-center justify-between gap-2 rounded-box bg-base-200 p-2 text-sm"
      >
        {if @snooze_until,
          do: "Snoozed until #{wake_day(@snooze_until)}.",
          else: "Not on the board — it's hidden."}
        <button type="button" class="btn btn-xs" phx-click="show_selected">Show it</button>
      </div>

      <dl class="grid grid-cols-[6rem_1fr] items-start gap-x-3 gap-y-3 text-sm [&>dt]:pt-0.5 [&>dt]:text-ink-faint">
        <dt>Type</dt>
        <dd class="join">
          <button
            :for={{label, gate?} <- [{"Task", false}, {"Gate", true}]}
            id={"type-" <> String.downcase(label)}
            type="button"
            class={["btn join-item btn-xs", @task.gate == gate? && "btn-active"]}
            aria-pressed={to_string(@task.gate == gate?)}
            phx-click="set_gate"
            phx-value-uuid={@task.uuid}
            phx-value-gate={to_string(gate?)}
          >
            {label}
          </button>
        </dd>

        <%= if @task.gate do %>
          <dt>Hide when cleared</dt>
          <dd>
            <.check
              id="hide-when-cleared"
              checked={@task.hide_when_cleared}
              event="set_hide_when_cleared"
              uuid={@task.uuid}
            >
              once none of its prerequisites is left on the board
            </.check>
          </dd>
        <% else %>
          <dt>Group</dt>
          <dd class="space-y-2">
            <div :if={@box} id="box-of-task" class="flex items-center gap-1">
              <span class="min-w-0 break-words">{@box.description}</span>
              <.remove
                id="leave-box"
                label={"Take it out of " <> @box.description}
                phx-click="leave_box"
                phx-value-uuid={@task.uuid}
              />
            </div>
            <p :if={@members != []}>holds {Edits.count(length(@members), "task")}</p>
            <button
              :if={@members == []}
              id="pick-box"
              type="button"
              class="btn btn-xs"
              phx-click="pick"
              phx-value-kind="box"
            >
              {if @box, do: "Reassign…", else: "Put in a box…"}
            </button>
            <form :if={!@box} id="add-inside" phx-submit="add_inside" class="join w-full">
              <input type="hidden" name="uuid" value={@task.uuid} />
              <input
                id={"add-inside-name-#{@task.uuid}-#{length(@members)}"}
                name="name"
                type="text"
                class="input input-xs join-item grow"
                placeholder="name a task to put inside"
                aria-label="Name of a task to put inside"
                autocomplete="off"
              />
              <button class="btn join-item btn-xs">Add</button>
            </form>
          </dd>

          <dt><label for={"width-#{@task.uuid}-#{@width_resets}"}>Width</label></dt>
          <dd>
            <form id="set-width" phx-change="set_width" phx-submit="set_width">
              <input type="hidden" name="uuid" value={@task.uuid} />
              <input
                id={"width-#{@task.uuid}-#{@width_resets}"}
                name="width"
                type="number"
                min="1"
                step="1"
                value={@task.width}
                class="input input-xs w-16"
                title="How many columns this task's card spans"
                phx-debounce="300"
                phx-blur="left_width"
                phx-value-uuid={@task.uuid}
              />
            </form>
          </dd>

          <dt>Tags</dt>
          <dd class="flex flex-wrap items-center gap-1">
            <span :for={tag <- @task.tags} class="badge gap-0.5 badge-sm badge-neutral">
              {tag}
              <.remove
                label={"Remove the tag " <> tag}
                phx-click="toggle_tag"
                phx-value-tag={tag}
              />
            </span>
            <button
              id="open-tags"
              type="button"
              class="btn btn-circle btn-xs"
              phx-click="open_tags"
              aria-label="Choose tags"
            >
              <.icon name="hero-plus" class="size-3" />
            </button>
          </dd>
        <% end %>

        <dt>In</dt>
        <dd id="links-in">
          <.link_rows document={@document} uuid={@task.uuid} side={:before} drawn={@drawn} />
        </dd>
        <dt>Out</dt>
        <dd id="links-out">
          <.link_rows document={@document} uuid={@task.uuid} side={:after} drawn={@drawn} />
        </dd>
      </dl>

      <button
        :if={@task.details == "" and not @show_details}
        id="add-permanent-note"
        type="button"
        class="btn self-start btn-xs"
        phx-click="add_permanent_note"
      >
        Add permanent note
      </button>
      <section :if={@task.details != "" or @show_details} class="space-y-1">
        <label for={"details-" <> @task.uuid} class="text-sm font-semibold">Permanent note</label>
        <.text_box
          id={"details-" <> @task.uuid}
          uuid={@task.uuid}
          field="details"
          value={@task.details}
          label="Permanent note"
          focus={@show_details}
          placeholder="Kept from job to job — how this task gets done"
          class="min-h-16 font-mono text-xs"
        />
      </section>

      <section class="space-y-1">
        <label for={"notes-" <> @task.uuid} class="text-sm font-semibold">Notes</label>
        <.text_box
          id={"notes-" <> @task.uuid}
          uuid={@task.uuid}
          field="notes"
          value={@task.notes}
          label="Notes"
          class="min-h-16 font-mono text-xs"
        />
      </section>
    </aside>
    """
  end

  defp done_title(%{gate: true}, _standing, _members),
    do: "A gate clears itself once nothing it waits on is outstanding"

  defp done_title(_task, %{done_by_members: true}, _members),
    do: "Finished because everything inside this box is. Reopen one of those to reopen this"

  defp done_title(_task, %{done: true}, _members), do: "Reopen this task"
  defp done_title(_task, _standing, []), do: "Mark this task complete"

  defp done_title(_task, _standing, _members),
    do: "Mark complete. Closes the box and hides what's inside"

  ## The Tunnel Vision screen

  @doc "Tunnel Vision's icon: a stone tunnel's mouth."
  attr :class, :any, default: "size-[19px] shrink-0"

  def tunnel_vision_icon(assigns) do
    ~H"""
    <svg viewBox="0 0 20 20" aria-hidden="true" class={@class}>
      <path
        fill="none"
        stroke="currentColor"
        stroke-width="1.4"
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M2 18 V10 A8 8 0 0 1 18 10 V18 M6 18 V10 A4 4 0 0 1 14 10 V18 M2 10 H6 M14 10 H18 M3.07 6 L6.54 8 M6 3.07 L8 6.54 M10 2 V6 M14 3.07 L12 6.54 M16.93 6 L13.46 8 M2 14 H6 M14 14 H18 M1 18 H19"
      />
    </svg>
    """
  end

  attr :document, :map, required: true
  attr :pick, :list, required: true

  def tunnel_vision_screen(assigns) do
    tasks = TunnelVision.stacked(assigns.document, assigns.pick)
    assigns = assign(assigns, tasks: tasks)

    ~H"""
    <dialog
      id="tunnel-vision-screen"
      phx-hook="TunnelVisionScreen"
      phx-mounted={JS.ignore_attributes(["open"])}
      aria-label="Tunnel Vision"
      class="modal bg-black/90! backdrop:bg-transparent"
    >
      <form method="dialog">
        <button
          id="tunnel-vision-close"
          class="btn fixed top-4 right-5 z-10 btn-circle btn-lg"
          aria-label="Close Tunnel Vision"
          title="Back to the board (Esc)"
          autofocus
        >
          <.icon name="hero-x-mark" class="size-6" />
        </button>
      </form>
      <%!-- The cards sit on the golden section, a little above the middle: the
           space below them is 1.618 times the space above. Taller than the
           screen, they scroll. --%>
      <div class="flex h-dvh w-full flex-col overflow-y-auto px-4 py-16 before:grow before:content-[''] after:grow-[1.618] after:content-['']">
        <div class="flex w-full shrink-0 justify-center gap-6 max-lg:flex-col max-lg:items-center">
          <ol id="tunnel-vision-list" class="flex w-full max-w-2xl flex-col gap-4">
            <li
              :for={{task, index} <- Enum.with_index(@tasks)}
              id={"tunnel-vision-task-" <> task.uuid}
              class={["card bg-base-100 shadow-xl", task.done && "opacity-50"]}
            >
              <div class="card-body gap-3 p-5">
                <div class="flex items-start gap-3">
                  <button
                    id={"tunnel-vision-tick-" <> task.uuid}
                    type="button"
                    role="checkbox"
                    aria-checked={to_string(task.done)}
                    aria-label={task.description}
                    title={if(task.done, do: "Reopen", else: "Mark complete")}
                    phx-click="tunnel_vision_done"
                    phx-value-uuid={task.uuid}
                    phx-value-done={to_string(!task.done)}
                    class="checkbox mt-1 checkbox-md checkbox-success"
                  />
                  <h2 class={[
                    "min-w-0 grow text-xl leading-snug font-semibold break-words",
                    task.done && "line-through"
                  ]}>
                    {if task.description == "", do: "(no description)", else: task.description}
                  </h2>
                  <div class="join shrink-0">
                    <button
                      id={"tunnel-vision-up-" <> task.uuid}
                      type="button"
                      phx-click="tunnel_vision_move"
                      phx-value-uuid={task.uuid}
                      phx-value-by="-1"
                      disabled={!TunnelVision.can_move?(@document, @pick, task.uuid, -1)}
                      aria-label="Move up"
                      title="Move up"
                      class="btn join-item btn-ghost btn-xs"
                    >
                      <.icon name="hero-arrow-up" class="size-3" />
                    </button>
                    <button
                      id={"tunnel-vision-down-" <> task.uuid}
                      type="button"
                      phx-click="tunnel_vision_move"
                      phx-value-uuid={task.uuid}
                      phx-value-by="1"
                      disabled={!TunnelVision.can_move?(@document, @pick, task.uuid, 1)}
                      aria-label="Move down"
                      title="Move down"
                      class="btn join-item btn-ghost btn-xs"
                    >
                      <.icon name="hero-arrow-down" class="size-3" />
                    </button>
                    <button
                      id={"tunnel-vision-drop-" <> task.uuid}
                      type="button"
                      phx-click="tunnel_vision_drop"
                      phx-value-uuid={task.uuid}
                      aria-label="Take off the screen"
                      title="Take off the screen. The task stays on the board"
                      class="btn join-item btn-ghost btn-xs"
                    >
                      <.icon name="hero-x-mark" class="size-3" />
                    </button>
                  </div>
                </div>
                <section :if={task.details != ""} class="space-y-1">
                  <label for={"tunnel-vision-details-" <> task.uuid} class="text-sm font-semibold">
                    Permanent note
                  </label>
                  <.text_box
                    id={"tunnel-vision-details-" <> task.uuid}
                    uuid={task.uuid}
                    field="details"
                    value={task.details}
                    label="Permanent note"
                    class="font-mono text-sm"
                  />
                </section>
                <section class="space-y-1">
                  <label for={"tunnel-vision-notes-" <> task.uuid} class="text-sm font-semibold">
                    Notes
                  </label>
                  <.text_box
                    id={"tunnel-vision-notes-" <> task.uuid}
                    uuid={task.uuid}
                    field="notes"
                    value={task.notes}
                    label="Notes"
                    class="min-h-16 font-mono text-sm"
                  />
                </section>
              </div>
              <span class="sr-only">{index + 1} of {length(@tasks)}</span>
            </li>
          </ol>
          <section
            id="tunnel-vision-pad"
            class="card w-full max-w-sm shrink-0 self-start bg-base-100 shadow-xl max-lg:max-w-2xl max-lg:self-center"
          >
            <div class="card-body gap-2 p-5">
              <label for="tunnel-vision-pad-text" class="text-lg font-semibold">Scratchpad</label>
              <textarea
                id="tunnel-vision-pad-text"
                phx-hook="TextBox"
                phx-update="ignore"
                data-field="scratchpad"
                data-saved=""
                rows="6"
                spellcheck="false"
                placeholder="Jot down whatever comes up"
                class="textarea min-h-40 w-full resize-none overflow-y-auto font-mono text-sm"
              ></textarea>
              <button
                id="tunnel-vision-pad-save"
                type="button"
                disabled
                title="Save as a temporary task on the board (Ctrl+Enter)"
                class="btn btn-sm btn-primary"
              >
                Save as task
              </button>
            </div>
          </section>
        </div>
      </div>
      <.shortcuts id="tunnel-vision-shortcuts" />
    </dialog>
    """
  end

  ## A temporary group

  attr :document, :map, required: true
  attr :name, :string, required: true

  def group_panel(assigns) do
    assigns =
      assign(assigns,
        column: Edits.temporary_group_column(assigns.document, assigns.name),
        tasks: Edits.parked(assigns.document, assigns.name)
      )

    ~H"""
    <aside
      id="group-panel"
      data-side-panel
      aria-label="Temporary group"
      class="absolute inset-y-0 right-0 z-10 flex w-[min(400px,100%)] flex-col gap-4 overflow-y-auto border-l border-base-300 bg-base-100 p-4 shadow-xl"
    >
      <div class="flex items-start gap-3">
        <.text_box
          id={"group-name-" <> Base.url_encode64(@name, padding: false)}
          uuid={@name}
          field="group-name"
          value={@name}
          label="Name"
          class="min-h-0 textarea-ghost px-2 py-1 text-lg leading-snug font-semibold"
        />
        <button
          id="close-group"
          type="button"
          class="btn btn-circle btn-ghost btn-sm"
          phx-click="deselect"
          aria-label="Close group"
        >
          <.icon name="hero-x-mark" class="size-4" />
        </button>
      </div>
      <p class="px-2 text-sm text-ink-faint">Temporary group</p>
      <div class="space-y-1 text-sm">
        <h2 class="font-semibold">Column</h2>
        <div id="group-column" class="join">
          <button
            :for={
              {label, column, title} <- [
                {"Auto", nil, "Wherever its tasks' own links put it"},
                {"Before next up", "before", "Just left of the Next Up Band"},
                {"Next up", "next", "In the Next Up Band"},
                {"After next up", "after", "Just right of the Next Up Band"}
              ]
            }
            id={"column-" <> (column || "auto")}
            type="button"
            title={title}
            aria-pressed={to_string(@column == column)}
            phx-click="set_group_column"
            phx-value-group={@name}
            phx-value-column={column}
            class={["btn join-item btn-xs", @column == column && "btn-active"]}
          >
            {label}
          </button>
        </div>
      </div>
      <div class="space-y-1 text-sm">
        <h2 class="font-semibold">Tasks</h2>
        <ul id="group-tasks" class="-mx-2">
          <li :for={task <- @tasks}>
            <button
              id={"group-task-" <> task.uuid}
              type="button"
              phx-click="select"
              phx-value-uuid={task.uuid}
              class={[
                "w-full cursor-pointer rounded-field px-2 py-1 text-left break-words hover:bg-base-200",
                task.done && "line-through opacity-60"
              ]}
            >
              {if task.description == "", do: "(no description)", else: task.description}
            </button>
          </li>
        </ul>
      </div>
    </aside>
    """
  end

  attr :id, :string, required: true
  attr :uuid, :string, required: true
  attr :field, :string, required: true
  attr :value, :string, required: true
  attr :label, :string, required: true
  attr :fresh, :boolean, default: false
  attr :focus, :boolean, default: false
  attr :next, :string, default: nil
  attr :placeholder, :string, default: nil
  attr :class, :string, default: nil

  # The `TextBox` hook fills it, sizes it and saves it on the way out.
  defp text_box(assigns) do
    ~H"""
    <textarea
      id={@id}
      phx-hook="TextBox"
      phx-update="ignore"
      data-uuid={@uuid}
      data-field={@field}
      data-saved={@value}
      data-fresh={@fresh}
      data-focus={@fresh or @focus}
      data-next={@next}
      rows="1"
      spellcheck="false"
      placeholder={@placeholder}
      aria-label={@label}
      class={["textarea w-full resize-none overflow-y-auto", @class]}
    ></textarea>
    """
  end

  attr :id, :string, required: true
  attr :checked, :boolean, required: true
  attr :event, :string, required: true
  attr :uuid, :string, required: true
  slot :inner_block, required: true

  defp check(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      role="checkbox"
      aria-checked={to_string(@checked)}
      phx-click={@event}
      phx-value-uuid={@uuid}
      phx-value-on={to_string(!@checked)}
      class="flex cursor-pointer items-start gap-2 text-left text-xs"
    >
      <span class="checkbox checkbox-xs" aria-checked={to_string(@checked)} aria-hidden="true" />
      <span>{render_slot(@inner_block)}</span>
    </button>
    """
  end

  attr :label, :string, required: true
  attr :rest, :global

  defp remove(assigns) do
    ~H"""
    <button
      type="button"
      class="btn btn-circle btn-ghost btn-xs"
      title={@label}
      aria-label={@label}
      {@rest}
    >
      <.icon name="hero-x-mark" class="size-3" />
    </button>
    """
  end

  attr :document, :map, required: true
  attr :uuid, :string, required: true
  attr :side, :atom, required: true
  attr :drawn, :any, required: true

  defp link_rows(assigns) do
    links =
      Enum.filter(assigns.document.links, fn link ->
        if assigns.side == :before, do: link.to == assigns.uuid, else: link.from == assigns.uuid
      end)

    assigns = assign(assigns, links: links)

    ~H"""
    <p :if={@links == []}>—</p>
    <ul>
      <li :for={link <- @links} class="flex items-center justify-between gap-1">
        <span
          class={[
            "min-w-0 break-words",
            link.temporary && "italic",
            faint?(link, @side, @drawn) && "text-ink-faint"
          ]}
          title={link.temporary && "Temporary link"}
        >
          {row_name(@document, link, @side)}
        </span>
        <.remove
          label={"Delete the link " <> if(@side == :before, do: "from ", else: "to ") <> row_name(@document, link, @side)}
          phx-click="remove_link"
          phx-value-from={link.from}
          phx-value-tag={link.from_tag}
          phx-value-to={link.to}
        />
      </li>
    </ul>
    """
  end

  defp faint?(%{from_tag: nil} = link, side, drawn), do: other_end(link, side) not in drawn
  defp faint?(_link, _side, _drawn), do: false

  defp row_name(document, %{from_tag: tag}, _side) when tag != nil do
    "tag: #{tag} — #{Edits.count(Edits.tag_count(document, tag), "task")}"
  end

  defp row_name(document, link, side) do
    Edits.task(document, other_end(link, side)).description
  end

  defp other_end(link, :before), do: link.from
  defp other_end(link, :after), do: link.to

  ## The selected task's buttons

  @doc """
  Rises from the bottom edge while growing, its bottom edge held, swells a
  little past its size and settles, in about a fifth of a second.
  """
  def pop_up do
    JS.transition(
      {"origin-bottom transition-[translate,scale] duration-200 ease-[cubic-bezier(0.34,1.56,0.64,1)] motion-reduce:transition-none",
       "translate-y-1/2 scale-60", "translate-y-0 scale-100"},
      time: 200
    )
  end

  @doc "Drops out of view below the bottom edge, to `out`, shrinking as it goes."
  def drop_down(out, shrink \\ "scale-100") do
    JS.transition(
      {"origin-bottom transition-[translate,scale] duration-200 ease-in motion-reduce:transition-none",
       "translate-y-0 scale-100", "#{out} #{shrink}"},
      time: 200
    )
  end

  attr :document, :map, required: true
  attr :task, :map, required: true
  attr :here, :boolean, required: true
  attr :armed, :boolean, required: true
  attr :snoozing, :boolean, required: true, doc: "whether the snooze row shows"

  attr :parking, :atom,
    required: true,
    doc: "nil, or `:list` or `:new` while the group list is up"

  def task_card(assigns) do
    ~H"""
    <div
      id="task-card"
      class="absolute bottom-0 left-1/2 z-20 flex min-h-28 max-w-full -translate-x-1/2 gap-1 rounded-t-box bg-info p-2 text-white shadow-xl"
      phx-mounted={pop_up()}
      phx-remove={drop_down("translate-y-full")}
      phx-click-away={@snoozing && "close_snooze"}
    >
      <.snooze_row :if={@snoozing} task={@task} />
      <div :if={@here and !@snoozing} class="flex flex-col">
        <.card_button id="add-prerequisite" phx-click="pick" phx-value-kind="before">
          <.icon name="hero-arrow-left" class="size-4" /> Add Prerequisite
        </.card_button>
        <.card_button id="add-dependent" phx-click="pick" phx-value-kind="after">
          <.icon name="hero-arrow-right" class="size-4" /> Add Dependent
        </.card_button>
        <.card_button
          :if={!@task.gate and Edits.members(@document, @task.uuid) == []}
          id="temporary-group"
          phx-click="step_parking"
          aria-pressed={to_string(@task.temporary_group != nil)}
          aria-expanded={to_string(@parking != nil)}
          class={@parking && "bg-error hover:bg-error aria-pressed:bg-error"}
          title={
            cond do
              @parking == :list -> "New temporary group — click again"
              @parking == :new -> "Close the list"
              @task.temporary_group -> "In #{@task.temporary_group} — click to change"
              true -> "Park this task in a temporary group"
            end
          }
        >
          <svg
            viewBox="0 0 16 16"
            aria-hidden="true"
            class="size-4 shrink-0 fill-none stroke-current stroke-[1.75]"
          >
            <rect x="1.5" y="1.5" width="13" height="13" rx="3.5" stroke-dasharray="3.4 2.4" />
          </svg>
          Temp Group
        </.card_button>
      </div>
      <div :if={!@snoozing} class="flex flex-col">
        <.card_button
          id="temporary"
          phx-click="set_temporary"
          phx-value-uuid={@task.uuid}
          phx-value-on={to_string(!@task.temporary)}
          aria-pressed={to_string(@task.temporary)}
          title={
            if @task.temporary,
              do: "Belongs to this job only — click to keep it job to job",
              else: "Kept job to job — click to make it belong to this job only"
          }
        >
          <.icon name="hero-clock" class="size-4" /> Temporary
        </.card_button>
        <.card_button
          :if={!@task.gate}
          id="card-tunnel-vision"
          phx-click="tunnel_vision_task"
          phx-value-uuid={@task.uuid}
          title={
            if Edits.members(@document, @task.uuid) == [],
              do: "Work on this task alone (T)",
              else: "Show this box alone (T)"
          }
        >
          <.tunnel_vision_icon /> Tunnel Vision
        </.card_button>
        <.card_button
          :if={!@task.gate}
          id="open-snooze"
          phx-click="open_snooze"
          aria-pressed={to_string(@task.snooze_until != nil)}
          title={
            if @task.snooze_until,
              do: "Snoozed until #{wake_day(@task.snooze_until)} — click to change",
              else: "Set this aside for a number of days"
          }
        >
          <.snooze_icon /> {if @task.snooze_until, do: "Snoozed", else: "Snooze"}
        </.card_button>
        <.card_button
          id="delete-task"
          phx-click="delete_clicked"
          class={@armed && "bg-error hover:bg-error"}
          title={if @armed, do: delete_label(@document, @task), else: "Delete this task"}
        >
          <.icon name="hero-trash" class="size-4" />
          {if @armed, do: "Click again", else: "Delete"}
        </.card_button>
      </div>
      <div
        :if={@parking}
        id="temporary-group-list"
        class="absolute bottom-0 left-full ml-2 flex max-h-72 w-44 flex-col overflow-y-auto rounded-t-box bg-info p-2 shadow-xl max-sm:bottom-full max-sm:left-0 max-sm:mb-2 max-sm:ml-0 max-sm:rounded-box"
      >
        <.card_button
          :for={{group, index} <- Enum.with_index(Edits.temporary_groups(@document))}
          id={"park-#{index}"}
          phx-click="park"
          phx-value-uuid={@task.uuid}
          phx-value-group={group}
          aria-pressed={to_string(group == @task.temporary_group)}
          title={if group == @task.temporary_group, do: "Take it out of #{group}", else: group}
        >
          <span class="truncate">{group}</span>
        </.card_button>
        <p
          :if={@parking == :list and Edits.temporary_groups(@document) == []}
          class="px-2 py-1 text-sm"
        >
          No groups yet. Click <b>Temp Group</b> again to name one.
        </p>
        <form :if={@parking == :new} id="new-group" phx-submit="park_in_new">
          <input type="hidden" name="uuid" value={@task.uuid} />
          <input
            id="new-group-name"
            name="group"
            type="text"
            placeholder="new group…"
            aria-label="New group's name"
            autocomplete="off"
            phx-mounted={JS.focus()}
            class="input input-sm w-full text-base-content"
          />
        </form>
      </div>
      <p
        :if={@armed}
        id="delete-summary"
        class="absolute bottom-full left-0 mb-2 w-full rounded-box bg-error p-2 text-center text-sm text-error-content"
      >
        {delete_label(@document, @task)}
      </p>
    </div>
    """
  end

  attr :task, :map, required: true

  defp snooze_row(assigns) do
    ~H"""
    <div id="snooze-row" class="flex flex-col justify-center gap-2 text-sm">
      <form id="snooze-form" phx-submit="snooze" class="flex items-center gap-2">
        <input type="hidden" name="uuid" value={@task.uuid} />
        <.card_button
          id="close-snooze"
          class="btn-circle justify-center"
          phx-click="close_snooze"
          aria-label="Back"
          title="Back (Esc)"
        >
          <.icon name="hero-arrow-left" class="size-4" />
        </.card_button>
        <span class="flex items-center gap-1 whitespace-nowrap"><.snooze_icon /> Snooze for</span>
        <%!-- The hook steps the count, so the page leaves it alone. --%>
        <div
          id="snooze-count"
          phx-hook="SnoozeCount"
          phx-update="ignore"
          data-longest={Edits.longest_snooze()}
          class="flex items-center gap-1"
        >
          <button
            type="button"
            data-step="-1"
            aria-label="One day fewer"
            class="btn btn-circle border-0 bg-white/15 text-white shadow-none btn-sm"
          >
            <.icon name="hero-minus" class="size-4" />
          </button>
          <input
            id="snooze-days"
            name="days"
            type="text"
            inputmode="numeric"
            value="1"
            required
            pattern="0*[1-9][0-9]{0,3}"
            title={"A whole number of days, from 1 to #{Edits.longest_snooze()}"}
            aria-label="Days"
            autocomplete="off"
            class="input input-sm w-14 border-0 bg-black/25 text-center text-white shadow-inner"
          />
          <button
            type="button"
            data-step="1"
            aria-label="One day more"
            class="btn btn-circle border-0 bg-white/15 text-white shadow-none btn-sm"
          >
            <.icon name="hero-plus" class="size-4" />
          </button>
          <span data-unit class="w-8">day</span>
        </div>
        <button
          id="snooze"
          type="submit"
          class="btn border-0 bg-white/15 font-normal text-white shadow-none btn-sm hover:bg-white/25"
        >
          Snooze
        </button>
      </form>
      <div :if={@task.snooze_until} class="flex items-center justify-between gap-2 pl-2">
        <span id="snoozed-until">Snoozed until {wake_day(@task.snooze_until)}</span>
        <.card_button id="end-snooze" phx-click="end_snooze" phx-value-uuid={@task.uuid}>
          Wake now
        </.card_button>
      </div>
    </div>
    """
  end

  # Three Zs stepping up and to the right, each larger than the last.
  defp snooze_icon(assigns) do
    ~H"""
    <svg
      viewBox="0 0 20 20"
      aria-hidden="true"
      class="size-4 shrink-0 fill-none stroke-current stroke-[1.75] [stroke-linecap:round] [stroke-linejoin:round]"
    >
      <path d="M 1.5 14 h 3.5 l -3.5 4.5 h 3.5 M 6.5 8 h 4.5 l -4.5 5.5 h 4.5 M 12 1.5 h 6.5 l -6.5 7.5 h 6.5" />
    </svg>
    """
  end

  @doc "A wake date as it reads on screen, such as \"Thu 15 Oct\"."
  def wake_day(text) do
    date = Date.from_iso8601!(text)
    this_year? = date.year == Document.today().year
    Calendar.strftime(date, if(this_year?, do: "%a %-d %b", else: "%a %-d %b %Y"))
  end

  defp delete_label(document, task) do
    everywhere = if task.temporary, do: "", else: " It goes from the checklist, for every bid."
    "#{Edits.delete_summary(document, task.uuid)}.#{everywhere}"
  end

  attr :class, :any, default: nil
  attr :rest, :global, include: ~w(disabled)
  slot :inner_block, required: true

  defp card_button(assigns) do
    ~H"""
    <button
      type="button"
      class={[
        "btn justify-start border-0 btn-ghost font-normal text-white shadow-none btn-sm hover:bg-white/15",
        "aria-pressed:bg-black/25 aria-pressed:shadow-inner disabled:text-white/40",
        @class
      ]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </button>
    """
  end

  ## The selected link

  attr :document, :map, required: true
  attr :link, :map, required: true

  def link_card(assigns) do
    ~H"""
    <div
      id="link-card"
      class="absolute right-4 bottom-4 z-10 w-[min(340px,calc(100%-2rem))] space-y-3 rounded-box border border-base-300 bg-base-100 p-4 text-sm shadow-xl"
    >
      <button
        type="button"
        class="btn absolute top-2 right-2 btn-circle btn-ghost btn-sm"
        phx-click="deselect"
        aria-label="Close link details"
      >
        <.icon name="hero-x-mark" class="size-4" />
      </button>
      <dl class="grid grid-cols-[3rem_1fr] gap-y-1 pr-8">
        <dt class="text-ink-faint">from</dt>
        <dd class="font-medium">
          {if @link.from_tag,
            do: "every task tagged “#{@link.from_tag}”",
            else: Edits.task(@document, @link.from).description}
        </dd>
        <dt class="text-ink-faint">to</dt>
        <dd class="font-medium">{Edits.task(@document, @link.to).description}</dd>
      </dl>
      <div class="join">
        <button
          :for={{label, temporary?} <- [{"Permanent", false}, {"Temporary", true}]}
          id={"link-" <> String.downcase(label)}
          type="button"
          class={["btn join-item btn-xs", @link.temporary == temporary? && "btn-active"]}
          aria-pressed={to_string(@link.temporary == temporary?)}
          phx-click="set_link_temporary"
          phx-value-on={to_string(temporary?)}
        >
          {label}
        </button>
      </div>
      <button id="delete-link" type="button" class="btn btn-error btn-sm" phx-click="delete_selected">
        Delete link
      </button>
    </div>
    """
  end

  ## Picking a task to link to, or a box

  attr :document, :map, required: true
  attr :picking, :map, required: true
  attr :query, :string, required: true
  attr :hits, :map, required: true

  def link_bar(assigns) do
    ~H"""
    <div
      id="link-bar"
      class="absolute top-4 left-1/2 z-20 w-[min(560px,calc(100%-2rem))] -translate-x-1/2 space-y-2 rounded-box border border-base-300 bg-base-100 p-3 text-sm shadow-xl"
    >
      <p>
        {prompt(@picking.kind)} <b>{Edits.name(@document, @picking.uuid)}</b>.
      </p>
      <form id="link-search" phx-change="search" phx-submit="create_picked" class="flex gap-2">
        <input
          id="link-query"
          name="query"
          type="text"
          value={@query}
          class="input input-sm grow"
          placeholder={
            if @picking.kind == :box,
              do: "Search, or name a new box",
              else: "Search, or name a new task"
          }
          aria-label="Search, or type a new name"
          autocomplete="off"
          phx-mounted={JS.focus()}
        />
        <button id="create-picked" class="btn btn-sm" disabled={String.trim(@query) == ""}>
          Create
        </button>
        <button type="button" class="btn btn-ghost btn-sm" phx-click="escape">Cancel</button>
      </form>
      <ul :if={String.trim(@query) != ""} id="link-hits" class="menu w-full p-0">
        <li :for={hit <- @hits.tasks}>
          <button
            id={"hit-" <> hit.uuid}
            type="button"
            phx-click="select"
            phx-value-uuid={hit.uuid}
          >
            <span class="min-w-0 grow break-words">{hit.description}</span>
            <span class="text-xs text-ink-faint">{hit.remark}</span>
          </button>
        </li>
        <li :for={{tag, index} <- Enum.with_index(@hits.tags)}>
          <button
            id={"tag-hit-#{index}"}
            type="button"
            phx-click="pick_tag"
            phx-value-tag={tag}
          >
            <span class="grow"><b>Tag:</b> {tag}</span>
            <span class="text-xs text-ink-faint">
              {Edits.count(Edits.tag_count(@document, tag), "task")}
            </span>
          </button>
        </li>
        <li :if={@hits.tasks == [] and @hits.tags == []} class="p-2 text-ink-faint">
          Nothing that fits matches. Create makes a new {if @picking.kind == :box,
            do: "box",
            else: "task"}.
        </li>
        <li :if={@hits.more > 0} class="p-2 text-ink-faint">
          {@hits.more} more match. Keep typing to narrow it down.
        </li>
      </ul>
    </div>
    """
  end

  defp prompt(:before), do: "Click or name what comes before"
  defp prompt(:after), do: "Click or name what comes after"
  defp prompt(:box), do: "Click or name the box to hold"

  ## Tags

  attr :task, :map, required: true
  attr :tags, :list, required: true

  def tag_picker(assigns) do
    ~H"""
    <div id="tag-picker" class="modal-open modal" role="dialog" aria-modal="true" aria-label="Tags">
      <div class="modal-box max-w-sm space-y-4">
        <h2 class="font-semibold">Tags on “{@task.description}”</h2>
        <div class="flex flex-wrap gap-2">
          <button
            :for={{tag, index} <- Enum.with_index(@tags)}
            id={"tag-#{index}"}
            type="button"
            class={["btn btn-xs", tag in @task.tags && "btn-primary"]}
            aria-pressed={to_string(tag in @task.tags)}
            phx-click="toggle_tag"
            phx-value-tag={tag}
          >
            {tag}
          </button>
        </div>
        <form id="new-tag" phx-submit="add_tag" class="flex gap-2">
          <input
            id={"new-tag-name-#{length(@task.tags)}"}
            name="tag"
            type="text"
            class="input input-sm grow"
            placeholder="new tag…"
            aria-label="New tag"
            autocomplete="off"
            phx-mounted={JS.focus()}
          />
          <button class="btn btn-sm">Add</button>
        </form>
        <div class="modal-action">
          <button id="close-tags" type="button" class="btn btn-sm" phx-click="close_tags">
            Close
          </button>
        </div>
      </div>
      <div class="modal-backdrop" phx-click="close_tags"></div>
    </div>
    """
  end

  @doc "The red frame around the window while new work joins the checklist."
  def permanent_frame(assigns) do
    ~H"""
    <div
      id="permanent-frame"
      class="pointer-events-none fixed inset-0 z-50 border-[6px] border-error shadow-[inset_0_0_48px_8px_color-mix(in_oklch,var(--color-error),transparent_40%)]"
    >
    </div>
    """
  end

  @shortcuts [
    {"On the board",
     [
       {"T",
        "Open Tunnel Vision on the active task, or with nothing selected, the last Tunnel Vision opened"},
       {"Delete", "Delete the active task, gate, box or link"},
       {"N", "Add a new task, as + Task does"},
       {"/", "Open the Search Card"},
       {"Ctrl+Z", "Undo"},
       {"Esc", "Close what's open, innermost first"}
     ]},
    {"In any multi-line text box",
     [{"Ctrl+J", "Move the cursor down a line"}, {"Ctrl+K", "Move the cursor up a line"}]},
    {"In a note box or the scratchpad",
     [
       {"Ctrl+L", "Add a checklist marker to the line, or tick / untick it"},
       {"Enter", "On a checklist line, start the next item"},
       {"Ctrl+Enter", "Save the note; in the scratchpad, save it as a task"}
     ]},
    {"In the search box", [{"Enter", "Next match"}, {"Shift+Enter", "Previous match"}]}
  ]

  @doc "The groups of keyboard shortcuts the ? panel lists, in order."
  def shortcuts, do: @shortcuts

  @doc """
  The ? button in the bottom-right corner, and the panel of keyboard shortcuts
  it opens upward. The panel is a popover, so the browser closes it on a second
  click of ?, a click outside it, or Escape, before anything else hears Escape.
  """
  attr :id, :string, required: true

  def shortcuts(assigns) do
    assigns = assign(assigns, groups: @shortcuts)

    ~H"""
    <button
      id={@id <> "-button"}
      type="button"
      popovertarget={@id}
      aria-label="Keyboard shortcuts"
      title="Keyboard shortcuts"
      class="btn fixed right-4 bottom-4 z-50 btn-circle text-lg font-bold shadow-lg"
    >
      ?
    </button>
    <div
      id={@id}
      popover
      class="fixed inset-auto right-4 bottom-18 m-0 max-h-[calc(100dvh-6rem)] w-max max-w-[calc(100vw-2rem)] overflow-y-auto rounded-box bg-base-100 p-4 text-base-content shadow-xl"
    >
      <table class="table table-xs">
        <tbody :for={{heading, rows} <- @groups}>
          <tr>
            <th
              colspan="2"
              class="pt-3 text-xs font-semibold tracking-wide text-base-content/60 uppercase"
            >
              {heading}
            </th>
          </tr>
          <tr :for={{key, does} <- rows}>
            <td class="w-0 whitespace-nowrap"><kbd class="kbd kbd-sm">{key}</kbd></td>
            <td>{does}</td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end
end
