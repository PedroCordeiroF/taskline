import Foundation

/// Estúdio de exemplo, todo inventado, para o modo Demo.
public enum StudioDemo {
    public static func files(today: Day) -> [(String, String)] {
        let d = today.value
        return [
            ("human/diario-de-decisoes.md", """
            ---
            type: note
            title: Diário de decisões
            tags: [decisões]
            updated: \(d)
            ---

            # Diário de decisões

            - Começar só pelo Mac; o iPhone entra depois.
            - =={w}Conta Apple Developer== só quando quisermos TestFlight.
            """),
            ("projects/kuroe/atualizacao-mac-e-iphone.md", """
            ---
            type: note
            title: Atualização de versão no Mac e iPhone
            project: Kuroe
            assignee: eu
            status: Em revisão
            favorite: true
            tags: [release, mac]
            uses: [Deploy Swift e CI@2]
            review: \(today.adding(days: 7).value)
            ---

            # Atualização de versão no Mac e iPhone

            A Fase 1 entrega só o Mac, =={a}assinado no próprio computador==, sem custo. Veja [[Deploy Swift e CI]].

            ## Antes de publicar

            - [ ] [[task:apple-developer]] Confirmar conta Apple Developer
            - [ ] [[task:build-mac]] Script de build assinado para o Mac
            - [ ] Escrever o passo a passo de instalação
            - [x] Desenhar o ícone Selo · Capuz

            | Aparelho | Como instala | Custo |
            |---|---|---|
            | Mac | arquivo .dmg | zero |
            | iPhone | Xcode | zero, expira em 7 dias |
            """),
            ("projects/kuroe/diagrama-de-release.md", """
            ---
            type: note
            title: Diagrama do release
            favorite: true
            status: Concluído
            tags: [release]
            ---

            # Diagrama do release

            ![[assets/fluxo-de-release.svg]]

            ```mermaid
            graph LR
              Código --> CI
              CI --> Mac
              CI --> iPhone
            ```
            """),
            ("projects/kuroe/notas-de-versao.md", """
            ---
            type: note
            title: Notas de versão 1.0
            favorite: true
            tags: [release]
            ---

            # Notas de versão 1.0

            Nova cara, 16 temas e um Estúdio para suas notas.
            """),
            ("skills/deploy-swift/SKILL.md", """
            ---
            type: skill
            title: Deploy Swift e CI
            scope: [Kuroe]
            rev: 3
            tags: [ci, mac]
            ---

            # Deploy Swift e CI

            Como compilar e entregar o app no Mac e no iPhone.

            1. Rodar os testes do Kit.
            2. Gerar o app e conferir o ícone.
            """),
            ("skills/base/assinatura-apple.md", """
            ---
            type: knowledge
            title: Assinatura Apple
            scope: [global]
            rev: 1
            tags: [apple]
            ---

            # Assinatura Apple

            Sem conta paga, o app no iPhone vale por 7 dias.
            """),
            ("skills/base/tom-de-voz.md", """
            ---
            type: knowledge
            title: Tom de voz
            scope: [Site novo]
            ---

            # Tom de voz

            Frases curtas, sem jargão.
            """),
            ("agents-outputs/notas-de-versao-1-1.md", """
            ---
            type: note
            title: Rascunho das notas 1.1
            author: assistente
            project: Kuroe
            tags: [release]
            ---

            # Rascunho das notas 1.1

            - Busca mais rápida.
            - Marca-texto em quatro cores.
            """),
            ("templates/reuniao.md", """
            ---
            type: note
            title: Reunião
            ---

            # Reunião

            ## Decidimos

            ## Próximos passos

            - [ ] 
            """),
            ("templates/diario.md", """
            ---
            type: note
            title: Diário
            ---

            # Diário de {{data}}

            ## Como foi o dia

            ## Gratidão

            ## Amanhã

            - [ ] 
            """),
            ("assets/fluxo-de-release.svg", """
            <svg xmlns="http://www.w3.org/2000/svg" width="360" height="80"><rect x="4" y="20" width="96" height="40" rx="10" fill="none" stroke="#888"/><text x="52" y="45" text-anchor="middle">Código</text><path d="M104 40h40" stroke="#888"/><rect x="148" y="20" width="64" height="40" rx="10" fill="none" stroke="#888"/><text x="180" y="45" text-anchor="middle">CI</text><path d="M216 40h40" stroke="#888"/><rect x="260" y="20" width="96" height="40" rx="10" fill="none" stroke="#888"/><text x="308" y="45" text-anchor="middle">Aparelhos</text></svg>
            """),
        ]
    }

    /// Uma proposta de IA já esperando o OK, para a revisão verde e vermelha.
    public static func proposal(for source: String) -> Proposal {
        let proposed = source.replacingOccurrences(of: "A Fase 1 entrega só o Mac,", with: "A Fase 1 entrega o Mac; o iPhone vem na Fase 2. O Mac sai")
        return Proposal(target: "projects/kuroe/atualizacao-mac-e-iphone.md", author: "dev-agent",
                        reason: "Deixar as duas fases claras.", base: source, proposed: proposed)
    }

    /// Preenche uma pasta vazia. Nunca sobrescreve o que já existe.
    public static func seed(_ vault: Vault, today: Day) throws {
        guard vault.docs().isEmpty else { return }
        for (path, text) in files(today: today) { try vault.write(path, text + "\n") }
        if let source = vault.source("projects/kuroe/atualizacao-mac-e-iphone.md") { try vault.save(proposal(for: source)) }
    }
}
