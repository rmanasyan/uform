defmodule UformWeb.CoachTextTest do
  use ExUnit.Case, async: true

  alias Uform.LLM.Error
  alias UformWeb.CoachText

  test "names the reasons the learner is most likely to see" do
    assert CoachText.reason(:timeout) == "AI took too long"
    assert CoachText.reason(:circuit_open) == "AI paused after errors"
    assert CoachText.reason(:bad_request) == "AI is unavailable"
    assert CoachText.reason(:max_tokens) == "AI answer was cut off"
    assert CoachText.reason(:off_catalog) == "AI named a skill outside the catalog"
  end

  test "every error reason has a text" do
    for reason <- Error.reasons() do
      assert CoachText.reason(reason) =~ "AI"
    end
  end

  test "every reason is a short phrase with no full stop" do
    for reason <- Error.reasons() do
      refute CoachText.reason(reason) =~ ".", "#{reason}: #{CoachText.reason(reason)}"
    end

    assert CoachText.reason(:throttled) == "Too many AI requests for now"
  end

  # A rejected request is our fault, not the learner's, and they can do no more
  # about it than about an outage, so it reads the same as :unavailable.
  test "every other error reason has its own text" do
    texts = Enum.map(Error.reasons() -- [:bad_request], &CoachText.reason/1)
    assert Enum.uniq(texts) == texts
    assert CoachText.reason(:bad_request) == CoachText.reason(:unavailable)
  end

  describe "adjust/3" do
    test "keep says nothing" do
      assert CoachText.adjust(%{action: :keep, pct: 0, reason: "Fine as it is."}) == nil
    end

    test "shorten says how many hours less and why, the reason as its own sentence" do
      assert CoachText.adjust(
               %{action: :shorten, pct: 20, reason: "You know the basics."},
               684
             ) == "This step could take about 2.3 h less (20%). You know the basics."
    end

    test "shorten without the estimate gives the percentage" do
      assert CoachText.adjust(%{action: :shorten, pct: 20, reason: "You know the basics."}) ==
               "This step could take about 20% less. You know the basics."
    end

    test "a shorten of nothing says nothing; a missing reason or full stop is handled" do
      assert CoachText.adjust(%{action: :shorten, pct: 0, reason: "x"}, 60) == nil

      assert CoachText.adjust(%{action: :shorten, pct: 10, reason: " "}, 600) ==
               "This step could take about 1 h less (10%)."

      assert CoachText.adjust(%{action: :shorten, pct: 10, reason: "Skim the start"}, 600) ==
               "This step could take about 1 h less (10%). Skim the start."
    end

    test "skip points at the screen's skip control by its label" do
      assert CoachText.adjust(%{action: :skip, pct: 0, reason: "You use it daily."}, 600) ==
               ~s|You may know this already. You use it daily. If so, skip it with "Skip, I know it".|

      assert CoachText.adjust(%{action: :skip, pct: 0, reason: nil}, nil, "Skip") ==
               ~s|You may know this already. If so, skip it with "Skip".|
    end

    test "a reason that starts its own sentence is capitalised" do
      assert CoachText.adjust(%{action: :shorten, pct: 10, reason: "you know the start"}, 600) ==
               "This step could take about 1 h less (10%). You know the start."
    end

    test "no adjustment, or an unknown one, says nothing" do
      assert CoachText.adjust(nil) == nil
      assert CoachText.adjust(%{action: :other, pct: 5, reason: "x"}) == nil
    end
  end

  describe "sentence/1" do
    test "capitalises, trims and ends with a full stop" do
      assert CoachText.sentence("  build a counter ") == "Build a counter."
    end

    test "keeps an ending that is already there, including a cut's ellipsis" do
      assert CoachText.sentence("Done!") == "Done!"
      assert CoachText.sentence("Scale the Deployment…") == "Scale the Deployment…"
    end

    test "a command or code span keeps its first letter" do
      assert CoachText.sentence("kubectl apply -f deployment.yaml") ==
               "kubectl apply -f deployment.yaml."

      assert CoachText.sentence("`mix new calc` and open it") == "`mix new calc` and open it."
      assert CoachText.sentence("./run.sh to start") == "./run.sh to start."
      assert CoachText.sentence("build a counter") == "Build a counter."
    end

    test "blank and non-text give nothing" do
      assert CoachText.sentence("  ") == ""
      assert CoachText.sentence(nil) == ""
    end
  end

  describe "glue_units/1" do
    @nbsp "\u00A0"

    test "joins a number to its unit so a line can't break between them" do
      assert CoachText.glue_units("That cuts 7.2 h, or 40 min, over 3 weeks and 1 week.") ==
               "That cuts 7.2#{@nbsp}h, or 40#{@nbsp}min, over 3#{@nbsp}weeks and 1#{@nbsp}week."

      assert CoachText.glue_units("You finish 11 days sooner, 1 day later.") ==
               "You finish 11#{@nbsp}days sooner, 1#{@nbsp}day later."
    end

    test "leaves other words and a number's other neighbours alone" do
      text = "Read 3 chapters, then the hash 5 of 5 hits, a 2 hx, 4 hourly."
      assert CoachText.glue_units(text) == text
    end

    test "joins the spelled-out units too" do
      assert CoachText.glue_units("Spend 20 minutes, then 2 hours or 3 hrs.") ==
               "Spend 20#{@nbsp}minutes, then 2#{@nbsp}hours or 3#{@nbsp}hrs."
    end

    test "keeps the plain space in the app's own figures" do
      assert UformWeb.Format.duration(432) == "7.2 h"
    end
  end
end
