defmodule TapirWeb.BoardComponents do
  @moduledoc """
  Draws a `Tapir.Board.Layout`.

  The board is two layers: an SVG drawing holding the links, boxes, gates and
  the Next Up Band, and above it the task cards, as HTML. The `Board` hook in
  `assets/js/board.js` pans and zooms both together.
  """
  use TapirWeb, :html

  import Tapir.Board.Layout, only: [n: 1]

  attr :layout, :map, required: true

  def board(assigns) do
    nodes = Enum.group_by(assigns.layout.nodes, & &1.kind)
    {over, under} = Enum.split_with(assigns.layout.links, & &1.over)

    assigns =
      assign(assigns,
        boxes: Map.get(nodes, :box, []),
        gates: Map.get(nodes, :gate, []),
        cards: Map.get(nodes, :card, []),
        links_under: under,
        links_over: over
      )

    ~H"""
    <div
      id="board"
      phx-hook="Board"
      data-band={@layout.band && Enum.map_join([:x, :y, :w, :h], " ", &n(@layout.band[&1]))}
      class="absolute inset-0 touch-none overflow-hidden bg-base-300"
    >
      <svg
        id="board-drawing"
        role="img"
        aria-label="The bid's tasks, laid out left to right"
        class="block size-full cursor-move"
      >
        <defs>
          <marker
            :for={{id, color} <- [{"arrow", "fill-line-strong"}, {"arrow-active", "fill-signal"}]}
            id={id}
            viewBox="0 0 10 10"
            refX="9"
            refY="5"
            markerWidth="7"
            markerHeight="7"
            orient="auto-start-reverse"
          >
            <path d="M 0 1 L 9 5 L 0 9 z" class={color} />
          </marker>
          <pattern
            id="temporary-stripes"
            width="16"
            height="16"
            patternUnits="userSpaceOnUse"
            patternTransform="rotate(-45)"
          >
            <rect width="16" height="16" class="fill-box" />
            <rect width="8" height="16" class="fill-base-content/9" />
          </pattern>
        </defs>
        <g id="board-view">
          <.link_line :for={link <- @links_under} link={link} />
          <.box :for={box <- @boxes} :key={box.id} node={box} />
          <.gate :for={gate <- @gates} :key={gate.id} node={gate} />
          <g :if={@layout.band} id="next-up-band" class="pointer-events-none">
            <rect
              x={n(@layout.band.x)}
              y={n(@layout.band.y)}
              width={n(@layout.band.w)}
              height={n(@layout.band.h)}
              rx="12"
              class="fill-line-strong/22"
            />
            <text
              x={n(@layout.band.x + 14)}
              y={n(@layout.band.y + 22)}
              class="fill-ink-faint font-mono text-[12px] tracking-[.14em] uppercase"
            >
              Next up
            </text>
          </g>
          <.link_line :for={link <- @links_over} link={link} />
          <.box_header :for={box <- @boxes} :key={box.id} node={box} />
        </g>
      </svg>
      <div class="pointer-events-none absolute inset-0 overflow-hidden">
        <div id="board-cards" class="absolute top-0 left-0">
          <.card :for={card <- @cards} :key={card.id} node={card} />
        </div>
      </div>
    </div>
    """
  end

  attr :link, :map, required: true

  defp link_line(assigns) do
    ~H"""
    <g class="group">
      <path
        d={@link.path}
        marker-end="url(#arrow)"
        class={[
          "fill-none stroke-line-strong stroke-[1.5] opacity-75",
          "group-hover:stroke-signal group-hover:stroke-[2.25] group-hover:opacity-100",
          "group-hover:[marker-end:url(#arrow-active)]",
          cond do
            @link.temporary -> "[stroke-dasharray:1.5_5] [stroke-linecap:round]"
            @link.tag -> "[stroke-dasharray:6_3_1.5_3]"
            @link.back -> "[stroke-dasharray:5_4]"
            true -> nil
          end
        ]}
      />
      <path d={@link.path} class="fill-none stroke-transparent stroke-16 cursor-default">
        <title>{@link.title}{link_note(@link)}</title>
      </path>
    </g>
    """
  end

  defp link_note(%{temporary: true}), do: "  (temporary)"
  defp link_note(%{tag: nil}), do: nil
  defp link_note(%{tag: tag}), do: "  (tag: #{tag})"

  attr :node, :map, required: true

  defp box(assigns) do
    ~H"""
    <rect
      id={dom_id(@node)}
      {position(@node)}
      x={n(@node.x)}
      y={n(@node.y)}
      width={n(@node.w)}
      height={n(@node.h)}
      rx="11"
      class={[
        "cursor-default stroke-[1.5]",
        @node.snoozed && "opacity-40",
        cond do
          @node.temporary_box -> "fill-signal-box stroke-signal/55 [stroke-dasharray:7_4]"
          @node.temporary -> "fill-[url(#temporary-stripes)] stroke-line-strong"
          true -> "fill-box stroke-line-strong"
        end,
        @node.done && "[stroke-dasharray:4_3]"
      ]}
    />
    """
  end

  # A box's title is drawn over every link and box.
  defp box_header(assigns) do
    ~H"""
    <g
      id={dom_id(@node) <> "-header"}
      data-header-of={@node.id}
      transform={"translate(#{n(@node.x)} #{n(@node.y)})"}
      class={["cursor-default", @node.snoozed && "opacity-40"]}
    >
      <g
        :if={!@node.temporary_box}
        id={"tick-" <> @node.id}
        transform="translate(14 13)"
        role="checkbox"
        aria-checked={to_string(@node.done)}
        aria-disabled={to_string(@node.done_by_members)}
        aria-label={@node.description}
        tabindex={if(@node.done_by_members, do: "-1", else: "0")}
        {tick_events(@node)}
        class={["group outline-none", !@node.done_by_members && "cursor-pointer"]}
      >
        <title>
          {if @node.done_by_members,
            do: "Everything inside this box is finished",
            else: "Mark complete"}
        </title>
        <rect
          width="15"
          height="15"
          rx="3.5"
          class={[
            "stroke-[1.25] group-focus-visible:stroke-signal group-focus-visible:stroke-2",
            if(@node.done,
              do: "fill-finished stroke-finished",
              else: "fill-base-100 stroke-line-strong"
            ),
            if(@node.done_by_members, do: "opacity-55", else: "group-hover:stroke-signal")
          ]}
        />
        <path
          :if={@node.done}
          d="M 3.5 8 L 6.4 11 L 11.5 4.4"
          class="fill-none stroke-base-100 stroke-2 [stroke-linecap:round] [stroke-linejoin:round]"
        />
      </g>
      <text class={[
        "font-semibold text-[length:calc(14px*var(--label-growth,1))]",
        cond do
          @node.done -> "fill-ink-faint line-through"
          @node.temporary_box -> "fill-signal-ink"
          true -> "fill-base-content"
        end
      ]}>
        <tspan
          :for={{line, index} <- Enum.with_index(@node.text.title)}
          x="36"
          y={if(index == 0, do: "26")}
          dy={if(index > 0, do: "1.2857em")}
        >
          {line}
        </tspan>
      </text>
      <.header_note lines={@node.text.details} top={@node.header.details_top} node={@node} />
      <line
        :if={@node.text.details != [] and @node.text.notes != []}
        x1="14"
        x2={n(@node.w - 14)}
        y1={@node.header.notes_top - 9}
        y2={@node.header.notes_top - 9}
        class="stroke-base-300"
      />
      <.header_note lines={@node.text.notes} top={@node.header.notes_top} node={@node} faint />
    </g>
    """
  end

  attr :lines, :list, required: true
  attr :top, :integer, required: true
  attr :node, :map, required: true
  attr :faint, :boolean, default: false

  defp header_note(assigns) do
    ~H"""
    <g :for={{line, index} <- Enum.with_index(@lines)}>
      <text
        x={n(23 + line.left)}
        y={@top + 2 + index * 13}
        class={[
          "font-mono text-[10.5px] whitespace-pre",
          cond do
            @node.done -> "fill-ink-faint"
            @faint -> "fill-ink-soft"
            true -> "fill-base-content"
          end
        ]}
      >
        {line.text}
      </text>
      <g
        :if={line.box}
        transform={"translate(#{n(23 + line.box.left)} #{@top - 7 + index * 13})"}
        class="stroke-ink-soft"
      >
        <rect
          width="10"
          height="10"
          rx="2"
          class={if(line.box.ticked, do: "fill-ink-soft", else: "fill-base-100")}
        />
        <path
          :if={line.box.ticked}
          d="M 2.2 5.2 L 4.3 7.4 L 7.9 2.8"
          class="fill-none stroke-base-100 stroke-[1.6]"
        />
      </g>
    </g>
    """
  end

  attr :node, :map, required: true

  defp gate(assigns) do
    ~H"""
    <g
      id={dom_id(@node)}
      {position(@node)}
      transform={"translate(#{n(@node.x)} #{n(@node.y)})"}
      class={["cursor-default", @node.snoozed && "opacity-40"]}
    >
      <title>{@node.description}</title>
      <circle
        cx={n(@node.w / 2)}
        cy={n(@node.h / 2)}
        r={n(@node.w / 2 - 1)}
        class={[
          "fill-gate stroke-[1.75]",
          if(@node.temporary,
            do: "stroke-signal [stroke-dasharray:7_4]",
            else: "stroke-primary"
          ),
          @node.cleared && "opacity-50 [stroke-dasharray:4_3]"
        ]}
      />
      <text
        y={n(@node.h / 2)}
        text-anchor="middle"
        class={[
          "font-semibold text-[length:calc(14px*var(--label-growth,1))]",
          if(@node.cleared, do: "fill-ink-faint", else: "fill-base-content")
        ]}
      >
        <%!-- In ems, so the label stays centred as it grows. --%>
        <tspan
          :for={{line, index} <- Enum.with_index(@node.text.title)}
          x={n(@node.w / 2)}
          dy={if(index == 0, do: first_line_offset(@node.text.title), else: "1.2857em")}
        >
          {line}
        </tspan>
      </text>
    </g>
    """
  end

  defp first_line_offset(lines), do: "#{n((5 - (length(lines) - 1) * 9) / 14)}em"

  defp card(assigns) do
    ~H"""
    <div
      id={dom_id(@node)}
      {position(@node)}
      title={@node.description}
      style={"width:#{n(@node.w)}px;height:#{n(@node.h)}px;transform:translate(#{n(@node.x)}px,#{n(@node.y)}px)"}
      class={[
        "card pointer-events-auto absolute top-0 left-0 bg-card shadow-md",
        @node.temporary &&
          "bg-[image:repeating-linear-gradient(-45deg,color-mix(in_srgb,var(--color-base-content)_9%,transparent)_0_8px,transparent_8px_16px)]",
        @node.snoozed && "opacity-40"
      ]}
    >
      <div class="card-body gap-2 p-3">
        <div class="flex items-start gap-2">
          <button
            id={"tick-" <> @node.id}
            type="button"
            role="checkbox"
            aria-checked={to_string(@node.done)}
            aria-label={@node.description}
            title={
              if(@node.done_by_members,
                do: "Everything inside this box is finished",
                else: "Mark complete"
              )
            }
            disabled={@node.done_by_members}
            {tick_events(@node)}
            class={[
              "checkbox checkbox-xs mt-px",
              !@node.done && "bg-card",
              @node.temporary && "shadow-sm"
            ]}
          />
          <div class={[
            "text-[14px] leading-[18px] font-medium",
            @node.done && "line-through"
          ]}>
            <div :for={line <- @node.text.title} class="whitespace-pre">{line}</div>
          </div>
        </div>
        <.card_note :if={@node.text.details != []} lines={@node.text.details} />
        <.card_note
          :if={@node.text.notes != []}
          lines={@node.text.notes}
          class={["opacity-70", @node.text.details != [] && "border-t border-base-300 pt-2"]}
        />
      </div>
    </div>
    """
  end

  attr :lines, :list, required: true
  attr :class, :any, default: nil

  defp card_note(assigns) do
    ~H"""
    <div class={["pl-[9px] font-mono text-[10.5px] leading-[13px]", @class]}>
      <div
        :for={line <- @lines}
        class="relative h-[13px]"
        style={"padding-left:#{n(line.left)}px"}
      >
        <span
          :if={line.box}
          class="checkbox absolute top-px size-[11px] cursor-default rounded-sm p-px"
          style={"left:#{n(line.box.left)}px"}
          aria-checked={to_string(line.box.ticked)}
        /><span class="whitespace-pre">{line.text}</span>
      </div>
    </div>
    """
  end

  # What the hook reads to frame the board and hold a card still.
  defp position(node) do
    %{
      "data-node" => node.id,
      "data-box" => node.drawn_in,
      "data-x" => n(node.x),
      "data-y" => n(node.y),
      "data-w" => n(node.w),
      "data-h" => n(node.h)
    }
  end

  defp tick_events(%{done_by_members: true}), do: %{}

  defp tick_events(node) do
    %{
      "phx-click" => "set_done",
      "phx-value-uuid" => node.id,
      "phx-value-done" => to_string(not node.done)
    }
  end

  # A temporary group's name can hold anything, spaces included.
  defp dom_id(%{temporary_box: true, description: name}) do
    "temporary-group-" <> Base.url_encode64(name, padding: false)
  end

  defp dom_id(node), do: "node-" <> node.id
end
