import { Component } from '@angular/core'
import { NzIconService } from 'ng-zorro-antd/icon'

import { fullColorIcons } from '@app/icons-provider.module'
import { CivicIconLiteral } from './generated/civic.icons'
import { NavigationEnd, Router } from '@angular/router'
import { environment } from 'environments/environment'
import { TranslateService } from '@ngx-translate/core';

declare let gtag: Function

@Component({
    selector: 'app-root',
    templateUrl: './app.component.html',
    styleUrls: ['./app.component.less'],
    standalone: false
})
export class AppComponent {
  constructor(private translate: TranslateService, private iconService: NzIconService, private router: Router) {
    // ===== i18n 语言初始化 =====
    this.translate.setDefaultLang('en-US');
    this.translate.use('zh-CN');  // 强制使用中文
    // ===== i18n 结束 =====

    this.addIcons(fullColorIcons)
    if (environment.production) {
      this.router.events.subscribe((event) => {
        if (event instanceof NavigationEnd) {
          gtag('config', 'UA-60119642-1', {
            page_path: event.urlAfterRedirects,
          })
        }
      })
    }
  }

  // TODO: switch to twotone civic custom icons ('civic-[entity]') exclusively.
  // Registering 'civic:[entity]' full color icons here for backwards compatibility
  private addIcons(icons: CivicIconLiteral[]): void {
    icons.forEach((icon: CivicIconLiteral) => {
      const regex = /Fullcolor/i
      const name = 'civic:' + icon.name.replace(regex, '')
      this.iconService.addIconLiteral(name, icon.data)
    })
  }
}
