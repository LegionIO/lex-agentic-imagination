# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Imagination, 'runner errors' do
  describe Legion::Extensions::Agentic::Imagination::Aurora::Runners::CognitiveAurora do
    subject(:runner) { Object.new.extend(described_class) }

    {
      detect_aurora: :detect_aurora, fade_all: :brilliant_events,
      list_brilliant: :brilliant_events, aurora_status: :aurora_report
    }.each do |operation, target|
      it "reports the original #{operation} engine exception through the native handler" do
        engine = Legion::Extensions::Agentic::Imagination::Aurora::Helpers::AuroraEngine.new
        error = IOError.new('cannot read event')
        allow(engine).to receive(target).and_raise(error)
        expect(runner).to receive(:handle_exception).with(error, level: :error, operation: operation).once
        expect(runner.public_send(operation, engine: engine)).to eq(success: false, error: error.message)
      end

      it "lets a broken #{operation} engine surface to its caller" do
        expect { runner.public_send(operation, engine: Object.new) }.to raise_error(NoMethodError)
      end
    end

    it 'rejects unsupported events independently of debug rendering' do
      [true, false].each do |render|
        allow(runner.log).to receive(:debug) { |&message| message.call if render }
        expect(runner.detect_aurora(type: :unknown)).to include(success: false, error: a_kind_of(String))
        expect(runner.detect_aurora(domain: :unknown)).to include(success: false, error: a_kind_of(String))
        expect(runner.aurora_status.dig(:report, :total_events)).to eq(0)
      end
    end

    it 'returns the public error result for invalid input before the engine changes state' do
      [[:type, nil], [:domain, nil], [:contributing_subsystems, [nil]], [:luminosity, nil], [:harmony_score, Float::NAN]].each do |key, value|
        expect(runner.detect_aurora(**{ key => value })).to include(success: false, error: a_kind_of(String))
      end
      expect(runner.list_brilliant(limit: -1)).to include(success: false, error: a_kind_of(String))
      expect(runner.aurora_status.dig(:report, :total_events)).to eq(0)
    end
  end

  describe Legion::Extensions::Agentic::Imagination::Origami::Runners::CognitiveOrigami do
    {
      create:         [:create_figure, { domain: 'logic', content: 'example' }],
      fold:           [:fold_figure, { id: 'figure', fold_type: :valley, axis: 'x' }],
      unfold:         [:unfold_figure, { id: 'figure' }],
      list_figures:   [:figures, {}],
      origami_status: [:origami_report, {}]
    }.each do |operation, (target, args)|
      it "retains the #{operation} validation result and reports the exception exactly once" do
        engine = Legion::Extensions::Agentic::Imagination::Origami::Helpers::OrigamiEngine.new
        error = ArgumentError.new('invalid figure')
        allow(engine).to receive(target).and_raise(error)
        expect(described_class).to receive(:handle_exception).with(error, level: :warn, operation: operation).once
        expect(described_class.public_send(operation, engine: engine, **args)).to eq(success: false, error: error.message)
      end
    end
  end
end
