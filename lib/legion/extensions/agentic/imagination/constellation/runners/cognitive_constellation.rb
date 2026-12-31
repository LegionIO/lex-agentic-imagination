# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Constellation
          module Runners
            module CognitiveConstellation
              include Legion::Logging::Helper
              extend self

              def discover_star(name:, domain:, content:,
                                magnitude: nil, spectral_class: nil, engine: nil, **)
                eng  = resolve_engine(engine)
                star = eng.discover_star(name: name, domain: domain, content: content,
                                         magnitude: magnitude, spectral_class: spectral_class)
                log.debug { 'action=discover_star status=completed' }
                { success: true, star: star.to_h }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :discover_star)
                { success: false, error: e.message }
              end

              def form_constellation(name:, pattern_type:, star_ids: [], engine: nil, **)
                eng = resolve_engine(engine)
                con = eng.form_constellation(name: name, pattern_type: pattern_type,
                                             star_ids: star_ids)
                log.debug { "action=form_constellation stars=#{star_ids.size}" }
                { success: true, constellation: con.to_h }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :form_constellation)
                { success: false, error: e.message }
              end

              def navigate(from_star_id:, target_domain:, engine: nil, **)
                eng     = resolve_engine(engine)
                results = eng.navigate(from_star_id:  from_star_id,
                                       target_domain: target_domain)
                log.debug { "action=navigate count=#{results.size}" }
                { success: true, stars: results.map(&:to_h), count: results.size }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :navigate)
                { success: false, error: e.message }
              end

              def list_stars(engine: nil, domain: nil, **)
                eng     = resolve_engine(engine)
                results = eng.all_stars
                results = results.select { |s| s.domain == domain.to_sym } if domain
                log.debug { "action=list_stars count=#{results.size}" }
                { success: true, stars: results.map(&:to_h), count: results.size }
              end

              def list_constellations(engine: nil, **)
                eng = resolve_engine(engine)
                log.debug { "action=list_constellations count=#{eng.all_constellations.size}" }
                { success:        true,
                  constellations: eng.all_constellations.map(&:to_h),
                  count:          eng.all_constellations.size }
              end

              def sky_status(engine: nil, **)
                eng = resolve_engine(engine)
                log.debug { 'action=sky_status status=completed' }
                { success: true, report: eng.sky_report }
              end

              include Legion::Extensions::Helpers::Lex if defined?(Legion::Extensions::Helpers::Lex)

              private

              def resolve_engine(engine)
                engine || default_engine
              end

              def default_engine
                @default_engine ||= Legion::Extensions::Agentic::Imagination::Constellation::Helpers::SkyEngine.new
              end
            end
          end
        end
      end
    end
  end
end
