# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Origami
          module Runners
            module CognitiveOrigami
              include Legion::Logging::Helper
              extend self

              include Legion::Extensions::Helpers::Lex if defined?(Legion::Extensions::Helpers::Lex)

              def create(domain:, content:, id: nil, engine: nil, **)
                eng = engine || default_engine
                figure = eng.create_figure(id: id, domain: domain, content: content)
                log.debug { "[cognitive_origami] create: id=#{figure.id[0..7]} domain=#{domain}" }
                { success: true, figure: figure.to_h }
              rescue ArgumentError => e
                log.warn("[cognitive_origami] create failed: #{e.message}")
                { success: false, error: e.message }
              end

              def fold(id:, fold_type:, axis:, engine: nil, **)
                eng = engine || default_engine
                result = eng.fold_figure(id: id, fold_type: fold_type, axis: axis)
                log.debug { "action=fold success=#{result[:success]} folds=#{result[:fold_count]}" }
                result
              rescue ArgumentError => e
                log.warn("[cognitive_origami] fold failed: #{e.message}")
                { success: false, error: e.message }
              end

              def unfold(id:, engine: nil, **)
                eng = engine || default_engine
                result = eng.unfold_figure(id: id)
                log.debug { "action=unfold success=#{result[:success]} folds=#{result[:fold_count]}" }
                result
              rescue ArgumentError => e
                log.warn("[cognitive_origami] unfold failed: #{e.message}")
                { success: false, error: e.message }
              end

              def list_figures(engine: nil, **)
                eng = engine || default_engine
                figures = eng.figures
                log.debug { "[cognitive_origami] list_figures: count=#{figures.size}" }
                { success: true, figures: figures, count: figures.size }
              rescue ArgumentError => e
                log.warn("[cognitive_origami] list_figures failed: #{e.message}")
                { success: false, error: e.message }
              end

              def origami_status(engine: nil, **)
                eng = engine || default_engine
                report = eng.origami_report
                log.debug { "[cognitive_origami] status: figures=#{report[:figure_count]} total_folds=#{report[:total_folds]}" }
                { success: true, report: report }
              rescue ArgumentError => e
                log.warn("[cognitive_origami] origami_status failed: #{e.message}")
                { success: false, error: e.message }
              end

              private

              def default_engine
                @default_engine ||= Helpers::OrigamiEngine.new
              end
            end
          end
        end
      end
    end
  end
end
