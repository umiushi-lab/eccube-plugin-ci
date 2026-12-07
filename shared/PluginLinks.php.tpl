<?php

/*
 * __HEADER__
 *
 * Copyright (c) Nobuhiko Kimoto
 *
 * For the full copyright and license information, please view the LICENSE
 * file that was distributed with this source code.
 */

namespace Plugin\__CODE__\Service;

use Doctrine\ORM\EntityManagerInterface;
use Eccube\Entity\Plugin;
use Symfony\Component\Routing\RouterInterface;

/**
 * 設定画面の「つながるプラグイン」.
 *
 * 一緒に入れると何が増えるかを、入っているか・入っていないかと一緒に見せる.
 * umiushi-lab のプラグインに同じ形で入っている（もとは eccube-plugin-ci/shared/）. 直すときは、もとを直して写す.
 */
class PluginLinks
{
    /** @var EntityManagerInterface */
    protected $entityManager;
    /** @var RouterInterface */
    protected $router;

    public function __construct(EntityManagerInterface $entityManager, RouterInterface $router)
    {
        $this->entityManager = $entityManager;
        $this->router = $router;
    }

    /**
     * @param array<int, array{code:string, name:string, gives:string, icon:string, route?:string}> $links route は、つながるのに要る相手のルート（古い版には無いもの）
     *
     * @return array<int, array{code:string, name:string, gives:string, icon:string, state:string}> state は on（使える）・off（入っていない）・disabled（入っているが無効）・old（有効だが版が古い）
     */
    public function build(array $links)
    {
        $result = [];
        foreach ($links as $link) {
            /** @var Plugin|null $Plugin */
            $Plugin = $this->entityManager->getRepository(Plugin::class)->findOneBy(['code' => $link['code']]);
            $link['state'] = !$Plugin ? 'off' : ($Plugin->isEnabled() ? 'on' : 'disabled');
            if ($link['state'] === 'on' && !empty($link['route']) && !$this->router->getRouteCollection()->get($link['route'])) {
                $link['state'] = 'old';
            }
            $result[] = $link;
        }
        // 使えるものを先に
        usort($result, function ($a, $b) {
            return ($a['state'] === 'on' ? 0 : 1) - ($b['state'] === 'on' ? 0 : 1);
        });

        return $result;
    }
}
