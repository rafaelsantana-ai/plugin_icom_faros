require 'net/http'
require 'uri'
require 'json'

module AssignmentNotifier
  class OpenaiService
    API_URL = 'https://api.openai.com/v1/chat/completions'

    def initialize(api_key, model = 'gpt-4o-mini')
      @api_key = api_key
      @model   = model.presence || 'gpt-4o-mini'
    end

    def analyze_issue(issue)
      return nil if @api_key.blank?

      similar = find_similar_issues(issue)
      prompt  = build_prompt(issue, similar)

      response = call_api(prompt)
      parse_response(response)
    rescue => e
      Rails.logger.error "[AssignmentNotifier] OpenAI erro: #{e.message}"
      nil
    end

    private

    # Busca até 2 tarefas fechadas com palavras-chave similares no assunto
    def find_similar_issues(issue)
      words = issue.subject.to_s
                           .gsub(/[^\w\s]/i, ' ')
                           .split
                           .select { |w| w.length > 3 }
                           .uniq
                           .first(4)

      return [] if words.empty?

      conditions = words.map { "#{Issue.table_name}.subject LIKE ?" }.join(' OR ')
      values     = words.map { |w| "%#{w}%" }

      Issue.joins(:status)
           .where("#{IssueStatus.table_name}.is_closed = ?", true)
           .where(conditions, *values)
           .where.not(id: issue.id)
           .order("#{Issue.table_name}.updated_on DESC")
           .limit(2)
    rescue => e
      Rails.logger.error "[AssignmentNotifier] Erro ao buscar similares: #{e.message}"
      []
    end

    def build_prompt(issue, similar_issues = [])
      description     = issue.description.to_s.truncate(800)
      due_date        = issue.due_date ? issue.due_date.strftime('%d/%m/%Y') : 'não definido'
      estimated_hours = issue.estimated_hours || 'não definido'

      recent_comments = issue.journals
                             .where.not(notes: [nil, ''])
                             .order(created_on: :desc)
                             .limit(3)
                             .map(&:notes)
                             .join("\n---\n")
                             .truncate(600)

      history_block = build_history_block(similar_issues)

      <<~PROMPT
        Você é um assistente que ajuda colaboradores da empresa iCom/Faros a entender e executar tarefas atribuídas no Redmine.
        Seu foco principal é: com base no histórico de tarefas similares já concluídas, explicar COMO o problema foi resolvido antes e o que será necessário para resolver agora.

        TAREFA ATUAL:
        ID: ##{issue.id}
        Assunto: #{issue.subject}
        Projeto: #{issue.project.name}
        Tipo: #{issue.tracker.name}
        Prioridade: #{issue.priority.name}
        Prazo: #{due_date}
        Horas estimadas: #{estimated_hours}

        Descrição:
        #{description.presence || 'Sem descrição.'}

        Comentários recentes:
        #{recent_comments.presence || 'Nenhum comentário.'}

        #{history_block}

        INSTRUÇÕES:
        Gere uma resposta em português com as seguintes seções (use exatamente estes títulos em negrito):

        **O que precisa ser feito**
        1-2 frases objetivas descrevendo a tarefa.

        **Como pode ser resolvido**
        Com base no histórico, descreva os passos práticos para resolver esta tarefa. Sempre cite o número da tarefa de referência usada como exemplo (ex: "Conforme resolvido na tarefa #123..."). Se a tarefa de referência tiver imagens ou arquivos anexados, mencione que eles podem ser consultados diretamente naquela tarefa. Se não houver histórico, sugira passos com base na descrição da tarefa atual.

        **Atenção**
        Alertas de prazo, risco ou dependência crítica. Omita se não houver nada relevante.

        Seja direto e prático. Máximo 200 palavras no total.
      PROMPT
    end

    def build_history_block(similar_issues)
      return "HISTÓRICO: Nenhuma tarefa similar encontrada no sistema." if similar_issues.empty?

      entries = similar_issues.map do |si|
        # Pega todos os comentários para ter contexto de resolução
        comments = si.journals
                     .where.not(notes: [nil, ''])
                     .order(created_on: :asc)
                     .map(&:notes)
                     .join(' | ')
                     .truncate(400)

        # Verifica se a tarefa possui anexos (imagens ou arquivos)
        attachments = si.attachments.to_a
        image_attachments = attachments.select { |a| a.content_type.to_s.start_with?('image/') }
        other_attachments = attachments.reject { |a| a.content_type.to_s.start_with?('image/') }

        attachment_info = []
        attachment_info << "Imagens anexadas (#{image_attachments.size}): #{image_attachments.map(&:filename).join(', ')}" if image_attachments.any?
        attachment_info << "Outros arquivos (#{other_attachments.size}): #{other_attachments.map(&:filename).join(', ')}" if other_attachments.any?

        <<~ENTRY
          Tarefa de referência: ##{si.id} — #{si.subject}
          Projeto: #{si.project.name} | Tipo: #{si.tracker.name} | Status final: #{si.status.name}
          Como foi resolvida (comentários): #{comments.presence || 'Sem comentários registrados.'}
          #{attachment_info.any? ? "Anexos disponíveis para consulta: #{attachment_info.join(' / ')}" : 'Sem anexos.'}
        ENTRY
      end

      "TAREFAS SIMILARES JÁ CONCLUÍDAS (use como referência de resolução):\n#{entries.join("\n---\n")}"
    end

    def call_api(prompt)
      uri  = URI(API_URL)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl      = true
      http.read_timeout = 20
      http.open_timeout = 10

      request = Net::HTTP::Post.new(uri)
      request['Content-Type']  = 'application/json'
      request['Authorization'] = "Bearer #{@api_key}"
      request.body = {
        model:       @model,
        messages:    [{ role: 'user', content: prompt }],
        max_tokens:  500,
        temperature: 0.3
      }.to_json

      http.request(request)
    end

    def parse_response(response)
      unless response.code == '200'
        Rails.logger.error "[AssignmentNotifier] OpenAI HTTP #{response.code}: #{response.body.truncate(200)}"
        return nil
      end

      data    = JSON.parse(response.body)
      content = data.dig('choices', 0, 'message', 'content')&.strip
      content ? markdown_to_html(content) : nil
    rescue JSON::ParseError => e
      Rails.logger.error "[AssignmentNotifier] OpenAI JSON parse error: #{e.message}"
      nil
    end

    # Converte markdown simples em HTML com títulos em negrito/sublinhado e parágrafos separados
    def markdown_to_html(text)
      html = ''
      text.strip.each_line do |raw_line|
        line = raw_line.strip
        next if line.empty? && html.end_with?('</p>')

        if line.match?(/\A\*\*(.+?)\*\*\z/)
          # Linha inteiramente título: **Título**
          title = line.gsub(/\*\*/, '')
          html += "<p class=\"ai-section-title\"><strong><u>#{title}</u></strong></p>"
        elsif line.empty?
          html += '<br>'
        else
          # Linha de conteúdo normal — inline bold se houver **texto**
          content = line.gsub(/\*\*(.+?)\*\*/) { "<strong>#{$1}</strong>" }
          html += "<p class=\"ai-section-body\">#{content}</p>"
        end
      end
      html
    end
  end
end
