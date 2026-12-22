# 🤖 Unified AI Provider System

The unified AI provider system provides a seamless interface for working with multiple LLM providers with automatic fallback.

## 🌟 Features

- **Multiple Provider Support**: OpenAI, Anthropic/Claude and Google Gemini; Ollama can be listed but not queried
- **Automatic Fallback**: If one provider fails, automatically try the next
- **Priority-based Selection**: Configure provider priorities
- **Unified CLI**: Single command interface for all providers

## 🚀 Quick Start

### Enable the System

```nix
features.ai.providers = {
  enable = true;
  defaultProvider = "openai";
  enableFallback = true;
  costOptimization = false;

  openai.enable = true;
  anthropic.enable = true;
  gemini.enable = true;
  ollama.enable = true;
};
```

### Basic Usage

```bash
# Use the enabled provider with the highest priority
ai-cli "Explain quantum computing"

# Use specific provider
ai-cli -p anthropic "Write a Python function"

# Enable fallback
ai-cli -f "Complex analysis task"

# Specific model
ai-cli -p openai -m gpt-4o "Generate documentation"
```

## 📋 CLI Commands

### Main Interface

```bash
ai-cli [OPTIONS] "prompt"
```

**Options:**

- `-p, --provider PROVIDER` - Use specific provider (openai|anthropic|gemini)
- `-m, --model MODEL` - Use specific model
- `-f, --fallback` - Enable fallback to other providers on failure
- `-c, --cost-optimize` - Accepted, but has no effect yet
- `-t, --timeout SECONDS` - Request timeout (default: 30)
- `-v, --verbose` - Verbose output
- `-l, --list-providers` - List available providers
- `-M, --list-models` - List available models for provider
- `-s, --status` - Show provider status
- `-h, --help` - Show help

### Management Commands

```bash
# List all providers
ai-cli -l

# Show provider status
ai-cli -s

# List models for specific provider
ai-cli -p openai -M
```

Without `-p`, `ai-cli` uses the enabled provider with the highest priority. `ai-chat` is the same command.

## ⚙️ Configuration

### Provider Priorities

Lower numbers = higher priority (1 = highest):

```nix
features.ai.providers = {
  openai.priority = 1;     # Highest priority
  anthropic.priority = 2;  # Second choice
  gemini.priority = 3;     # Third choice
  ollama.priority = 4;     # Fallback/local
};
```

### Model Configuration

Each provider has configurable models:

```nix
ai.providers = {
  openai = {
    models = ["gpt-4o" "gpt-4o-mini" "gpt-3.5-turbo"];
    defaultModel = "gpt-4o-mini";
  };

  anthropic = {
    models = ["claude-3-5-sonnet-20241022" "claude-3-5-haiku-20241022"];
    defaultModel = "claude-3-5-sonnet-20241022";
  };
};
```

### API Key Management

API keys are managed through Agenix secrets:

- `/run/agenix/api-openai` - OpenAI API key
- `/run/agenix/api-anthropic` - Anthropic API key
- `/run/agenix/api-gemini` - Google Gemini API key

Ollama doesn't require API keys (local models).

## 🔍 Provider Status

Check provider availability:

```bash
ai-cli --status
```

Example output:

```text
AI Provider Status
==================
Default provider: openai
Config file: /etc/ai-providers.json

Available providers:
===================
openai       Priority: 1, Model: gpt-4o-mini             ✓
anthropic    Priority: 2, Model: claude-3-5-sonnet-20241022 ✓
gemini       Priority: 3, Model: gemini-1.5-flash        ✓
ollama       Priority: 4, Model: mistral-small3.1        ✓

System Status:
==============
Ollama service: Running

API Keys:
  openai: ✓
  anthropic: ✓
  gemini: ✓
```

## 🏗️ Architecture

### Configuration Flow

```text
Host Configuration
    ↓
Feature Flags (features.ai.providers)
    ↓
Provider Modules (modules/ai/providers/)
    ↓
JSON Config (/etc/ai-providers.json)
    ↓
CLI Tools (ai-cli, ai-chat)
```

### Module Structure

```text
modules/ai/providers/
├── default.nix          # Main provider configuration
├── openai.nix          # OpenAI-specific setup
├── anthropic.nix       # Claude-specific setup
├── gemini.nix          # Gemini-specific setup
├── ollama.nix          # Ollama-specific setup
└── unified-client.nix  # CLI tools
```

## 🔄 Fallback Behavior

When fallback is enabled:

1. Try primary provider (based on priority or specified)
2. On failure, try next available provider by priority
3. If all providers fail, exit with error

## 📝 Examples

### Development Workflow

```bash
# Code review with fallback
ai-cli -f "Review this code for security issues: $(cat script.py)"

# One provider
ai-cli -p anthropic "Help me debug this function"
```

### Multi-Provider Analysis

```bash
# Compare responses from different providers
ai-cli -p openai "Explain quantum computing"
ai-cli -p anthropic "Explain quantum computing"
ai-cli -p gemini "Explain quantum computing"
```

## 🚨 Troubleshooting

### Common Issues

1. **API Key Not Found**

   ```bash
   ai-cli --status  # Check API key status
   # Ensure secrets are properly deployed
   ```

2. **Ollama Service Not Running**

   ```bash
   systemctl start ollama
   ollama list
   ```

3. **Provider Timeout**

   ```bash
   ai-cli -t 60 "prompt"  # Increase timeout
   ```

4. **Model Not Available**

   ```bash
   ai-cli -p provider -M  # List available models
   ```

### Debug Mode

```bash
ai-cli -v "prompt"  # Verbose output for debugging
```

## 🔄 Migration from Legacy Setup

The new system maintains backward compatibility:

- Existing `chatgpt-cli`, `gemini-cli` commands still work
- Old environment variables are preserved
- Gradual migration is supported

To migrate:

1. Enable unified providers: `features.ai.providers.enable = true`
2. Configure provider priorities
3. Test with `ai-cli`
4. Gradually replace direct tool usage with unified interface

## 📚 Related Documentation

- [API Keys Management](../../secrets/api-keys.nix)
- [Ollama Configuration](../../services/ollama/)
- [Shell Integration](../../../home/shell/)
- [Feature Flags](../../common/features.nix)
