import { Badge, Container, Group, Stack, Text, Title } from '@mantine/core'
import { useQuery } from '@tanstack/react-query'
import { useTranslation } from 'react-i18next'

import { fetchHealth } from './api/health'

export default function App() {
  const { t } = useTranslation()
  const health = useQuery({ queryKey: ['healthz'], queryFn: fetchHealth, retry: false })

  const status = health.isPending ? 'checking' : health.isSuccess ? 'ok' : 'down'
  const color = { checking: 'gray', ok: 'green', down: 'red' }[status]

  return (
    <Container size="sm" py="xl">
      <Stack gap="md">
        <Title order={1}>{t('app.name')}</Title>
        <Text c="dimmed">{t('app.tagline')}</Text>
        <Text>{t('app.skeleton')}</Text>
        <Group gap="xs">
          <Text fw={500}>{t('health.title')}:</Text>
          <Badge color={color}>{t(`health.${status}`)}</Badge>
        </Group>
      </Stack>
    </Container>
  )
}
